use crate::sample::Bucket;
use std::collections::BTreeMap;

type Timeline = BTreeMap<i64, Bucket>;
const LIVE: i64 = 900;
const DAY: i64 = 86_400;
const BIN: i64 = 300;
const FLUSH: i64 = 1800;
const MAX_PENDING: usize = (DAY / BIN) as usize;

pub struct History {
    live: Timeline,
    memory: Timeline,
    pending: Timeline,
    balanced: bool,
    due: i64,
    pub truncated: bool,
    pub buffer_bytes: usize,
}

fn trim(values: &mut Timeline, now: i64, span: i64, mut remove: impl FnMut(Bucket)) {
    while values
        .first_key_value()
        .is_some_and(|(&k, _)| k <= now.saturating_sub(span))
    {
        if let Some((_, bucket)) = values.pop_first() {
            remove(bucket);
        }
    }
    while values.last_key_value().is_some_and(|(&k, _)| k > now) {
        if let Some((_, bucket)) = values.pop_last() {
            remove(bucket);
        }
    }
}

impl History {
    pub fn new(balanced: bool, now: i64) -> Self {
        Self {
            live: Timeline::new(),
            memory: Timeline::new(),
            pending: Timeline::new(),
            balanced,
            due: now.saturating_add(FLUSH),
            truncated: false,
            buffer_bytes: 0,
        }
    }

    pub fn configure(&mut self, balanced: bool, now: i64) {
        self.balanced = balanced;
        self.due = now.saturating_add(FLUSH);
    }

    pub fn add(&mut self, sample: &Bucket, now: i64) -> bool {
        trim(&mut self.live, now, LIVE, |_| {});
        trim(&mut self.memory, now, DAY, |b| {
            self.buffer_bytes -= b.buffer_bytes()
        });
        self.live.entry(now).or_default().merge(sample);
        let key = now / BIN * BIN;
        // Account only for the bucket being changed, even with a full day in RAM.
        let target = if self.balanced {
            &mut self.pending
        } else {
            &mut self.memory
        };
        let entry = target.entry(key);
        if let std::collections::btree_map::Entry::Occupied(ref old) = entry {
            self.buffer_bytes -= old.get().buffer_bytes();
        }
        let bucket = entry.or_default();
        bucket.merge(sample);
        self.buffer_bytes += bucket.buffer_bytes();
        if !self.balanced {
            return false;
        }
        if self.pending.len() > MAX_PENDING {
            if let Some((_, b)) = self.pending.pop_first() {
                self.buffer_bytes -= b.buffer_bytes();
            }
            self.truncated = true;
        }
        if now >= self.due {
            // Failed writes keep the batch but do not cause a retry on every tick.
            self.due = now.saturating_add(FLUSH);
            return true;
        }
        false
    }

    pub fn has_pending(&self) -> bool {
        !self.pending.is_empty()
    }

    // Only called after the platform adapter successfully persists the entire batch.
    pub fn saved(&mut self, now: i64, include_memory: bool) {
        self.pending.clear();
        if include_memory {
            self.memory.clear();
        }
        self.buffer_bytes = self.memory.values().map(Bucket::buffer_bytes).sum();
        self.due = now.saturating_add(FLUSH);
    }

    pub fn live(&self, now: i64, mut visit: impl FnMut(i64, &Bucket)) {
        for (&key, value) in self.live.range(now.saturating_sub(LIVE - 1)..=now) {
            visit(key, value);
        }
    }

    // A mode switch may split one five-minute interval across both stores.
    pub fn batch(
        &self,
        now: i64,
        memory: bool,
        from: i64,
        until: i64,
        mut visit: impl FnMut(i64, &Bucket),
    ) {
        if from >= until {
            return;
        }
        let floor = now.saturating_sub(DAY);
        for (&key, pending) in self.pending.range(from..until) {
            if let Some(ram) = self
                .memory
                .get(&key)
                .filter(|_| memory && key > floor && key <= now)
            {
                let mut combined = pending.clone();
                combined.merge(ram);
                visit(key, &combined);
            } else {
                visit(key, pending);
            }
        }
        if memory {
            for (&key, ram) in self.memory.range(from..until) {
                if key > floor && key <= now && !self.pending.contains_key(&key) {
                    visit(key, ram);
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample(n: u64) -> Bucket {
        let mut b = Bucket::default();
        b.totals.has_disk = true;
        b.totals.disk = n;
        b.totals.seconds = 1.;
        b.totals.samples = 1;
        b.record("Helper", "Editor", n, 1.);
        b
    }

    #[test]
    fn full_day_in_ram_is_bounded_and_never_requests_a_save() {
        let mut h = History::new(false, 0);
        let b = sample(1);
        for tick in 0..=DAY {
            assert!(!h.add(&b, tick));
        }
        assert_eq!(h.live.len(), 900);
        assert_eq!(h.memory.len(), 288);
        assert!(!h.has_pending());
        let mut count = 0;
        h.batch(DAY, true, 0, i64::MAX, |_, _| count += 1);
        assert_eq!(count, 288);
        assert_eq!(h.memory[&DAY].totals.samples, 1);
        h.add(&b, 10);
        assert_eq!(h.live.len(), 1);
        assert_eq!(h.memory.len(), 1);
    }

    #[test]
    fn mixed_storage_and_retry_do_not_leak_or_duplicate() {
        let mut h = History::new(false, 0);
        h.add(&sample(10), 5);
        h.configure(true, 6);
        h.add(&sample(20), 7);
        for _ in 0..2 {
            h.batch(8, false, 0, 300, |_, b| assert_eq!(b.totals.disk, 20));
        }
        let mut merged = Vec::new();
        h.batch(8, true, 0, 300, |_, b| merged.push(b.totals.disk));
        assert_eq!(merged, [30]);
        h.saved(10, false);
        assert!(!h.has_pending());
        assert_eq!(h.memory[&0].totals.disk, 10);
        h.saved(11, true);
        h.batch(11, true, 0, 300, |_, _| panic!("unexpected duplicate"));
    }

    #[test]
    fn buffer_estimate_tracks_only_unsaved_buckets() {
        let mut h = History::new(false, 0);
        assert_eq!(h.buffer_bytes, 0);
        h.add(&sample(1), 1);
        let first = h.buffer_bytes;
        assert!(first > 0);
        h.add(&sample(2), 2);
        assert_eq!(h.buffer_bytes, first);
        let mut other = sample(2);
        other.record("別的程序", "App", 3, 3.);
        h.add(&other, 3);
        assert!(h.buffer_bytes > first);
        h.add(&sample(1), DAY);
        assert_eq!(h.buffer_bytes, first);
        h.configure(true, DAY);
        h.add(&sample(1), DAY + 1);
        assert_eq!(h.buffer_bytes, first * 2);
        h.saved(DAY + 1, false);
        assert_eq!(h.buffer_bytes, first);
        h.saved(DAY + 1, true);
        assert_eq!(h.buffer_bytes, 0);
        assert!(!h.live.is_empty());
    }

    #[test]
    fn balanced_cadence_and_bounded_failures() {
        let mut h = History::new(true, 0);
        let b = sample(1);
        assert!(!h.add(&b, 1799));
        assert!(h.add(&b, 1800));
        assert!(!h.add(&b, 1801));
        assert!(h.add(&b, 3600));
        for i in 13..=310 {
            h.add(&b, i * BIN);
        }
        assert!(h.truncated);
        assert_eq!(h.pending.len(), 288);
        assert_eq!(h.buffer_bytes, 288 * b.buffer_bytes());
    }
}
