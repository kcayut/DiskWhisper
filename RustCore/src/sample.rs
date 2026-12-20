use std::collections::{BTreeMap, HashMap};

#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct Process {
    pid: i32,
    start: u64,
    written: u64,
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct Device {
    id: u64,
    bytes: u64,
    known: bool,
}

#[repr(C)]
#[derive(Clone, Copy, Default, Debug, PartialEq)]
pub struct Writer {
    pub bytes: u64,
    pub peak: f64,
    pub peak_time: f64,
    pub active: f64,
}

impl Writer {
    fn merge(&mut self, other: &Self) {
        self.bytes = self.bytes.saturating_add(other.bytes);
        self.active += other.active;
        if other.peak > self.peak {
            self.peak = other.peak;
            self.peak_time = other.peak_time;
        }
    }
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
pub struct Totals {
    pub disk: u64,
    pub monitor: u64,
    pub seconds: f64,
    pub samples: u64,
    pub detailed: u64,
    pub has_disk: bool,
}

type Ranking = BTreeMap<String, Writer>;

#[derive(Clone, Default)]
pub struct Bucket {
    pub totals: Totals,
    pub writers: Ranking,
    pub apps: Option<Ranking>,
}

fn merge_ranking(target: &mut Ranking, source: &Ranking) {
    for (name, value) in source {
        if let Some(entry) = target.get_mut(name) {
            entry.merge(value);
        } else {
            target.insert(name.clone(), *value);
        }
    }
}

impl Bucket {
    // Estimate the persistable payload, not RSS. Reserve spare B-tree slots and node
    // overhead, and count name allocations in both process and grouped rankings.
    pub fn buffer_bytes(&self) -> usize {
        use std::mem::size_of;
        fn ranking(rows: &Ranking) -> usize {
            rows.len() * (2 * size_of::<(String, Writer)>() + 16)
                + rows.keys().map(String::capacity).sum::<usize>()
        }
        2 * size_of::<(i64, Bucket)>()
            + ranking(&self.writers)
            + self.apps.as_ref().map_or(0, ranking)
    }

    pub fn merge(&mut self, other: &Self) {
        let t = &mut self.totals;
        let add = other.totals;
        t.has_disk |= add.has_disk;
        t.disk = t.disk.saturating_add(add.disk);
        t.monitor = t.monitor.saturating_add(add.monitor);
        t.seconds += add.seconds;
        t.samples = t.samples.saturating_add(add.samples);
        t.detailed = t.detailed.saturating_add(add.detailed);
        if self.apps.is_some() || other.apps.is_some() {
            let grouped = self.apps.get_or_insert_with(|| self.writers.clone());
            merge_ranking(grouped, other.apps.as_ref().unwrap_or(&other.writers));
        }
        merge_ranking(&mut self.writers, &other.writers);
    }

    // Resolve names only for writers. Sum all matching processes before computing rate.
    pub fn record(&mut self, process: &str, app: &str, bytes: u64, stamp: f64) {
        let seconds = self.totals.seconds;
        if seconds <= 0.0 || bytes == 0 {
            return;
        }
        let add = |rows: &mut Ranking, name: &str| {
            let entry = rows.entry(name.to_owned()).or_default();
            entry.bytes = entry.bytes.saturating_add(bytes);
            entry.peak = entry.bytes as f64 / seconds;
            entry.peak_time = stamp;
            entry.active = seconds;
        };
        if app != process && self.apps.is_none() {
            self.apps = Some(self.writers.clone());
        }
        if let Some(grouped) = &mut self.apps {
            add(grouped, app);
        }
        add(&mut self.writers, process);
    }
}

// On success current counters become deltas. The host retains its unmodified snapshot.
pub fn difference(
    old: &[Process],
    current: &mut [Process],
    previous: Device,
    now: Device,
    seconds: f64,
    detailed: bool,
    own_pid: i32,
) -> Option<Bucket> {
    let limit = if detailed { 10.0 } else { 15.0 };
    if !seconds.is_finite() || seconds <= 0.0 || seconds > limit {
        return None;
    }
    let mut value = Bucket::default();
    let totals = &mut value.totals;
    totals.seconds = seconds;
    totals.samples = 1;
    totals.detailed = u64::from(detailed);
    if previous.known && now.known && previous.id == now.id && now.bytes >= previous.bytes {
        totals.has_disk = true;
        totals.disk = now.bytes - previous.bytes;
    }
    let prior: HashMap<_, _> = old.iter().map(|p| ((p.pid, p.start), p.written)).collect();
    for p in current {
        p.written = prior
            .get(&(p.pid, p.start))
            .map_or(0, |last| p.written.saturating_sub(*last));
        if p.pid == own_pid {
            totals.monitor = p.written;
        }
    }
    Some(value)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn process(pid: i32, start: u64, written: u64) -> Process {
        Process {
            pid,
            start,
            written,
        }
    }

    #[test]
    fn new_reused_reset_and_disappeared_processes_are_not_charged() {
        let old = [
            process(1, 1, 5),
            process(2, 1, 20),
            process(3, 1, 5),
            process(4, 1, 10),
        ];
        let mut now = [
            process(3, 2, 300),
            process(7, 1, 100),
            process(1, 1, 20),
            process(2, 1, 2),
        ];
        let sample = difference(
            &old,
            &mut now,
            Device::default(),
            Device::default(),
            1.,
            true,
            1,
        )
        .unwrap();
        assert_eq!(now.map(|p| p.written), [0, 0, 15, 0]);
        assert_eq!(sample.totals.monitor, 15);
        assert!(!sample.totals.has_disk);
    }

    #[test]
    fn device_reset_replacement_and_clock_jump() {
        let d = Device {
            id: 1,
            known: true,
            bytes: 20,
        };
        let sample = |device, elapsed| difference(&[], &mut [], d, device, elapsed, true, 1);
        assert!(sample(d, 10.).unwrap().totals.has_disk);
        assert!(!sample(Device { id: 2, ..d }, 1.).unwrap().totals.has_disk);
        assert!(
            !sample(Device { bytes: 1, ..d }, 1.)
                .unwrap()
                .totals
                .has_disk
        );
        for elapsed in [-1., 0., 10.01, f64::NAN] {
            assert!(sample(d, elapsed).is_none());
        }
    }

    #[test]
    fn app_peak_and_active_are_per_interval() {
        let mut first = Bucket::default();
        first.totals.seconds = 2.;
        first.record("Editor", "Editor", 20, 5.);
        first.record("Helper", "Editor", 15, 5.);
        first.record("Helper", "Editor", 5, 5.);
        let mut next = Bucket::default();
        next.totals.seconds = 1.;
        next.record("Editor", "Editor", 18, 6.);
        first.merge(&next);
        assert_eq!(first.writers["Helper"].active, 2.);
        assert_eq!(
            first.apps.unwrap()["Editor"],
            Writer {
                bytes: 58,
                peak: 20.,
                peak_time: 5.,
                active: 3.
            }
        );
    }
}
