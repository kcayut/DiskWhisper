//! Each validated file builds a temporary report. Combining files is all-or-nothing.
use crate::sample::Bucket;
use std::collections::BTreeMap;

#[derive(Default)]
pub struct Report {
    pub total: Bucket,
    pub bins: BTreeMap<i64, Bucket>,
    written: u64,
}

impl Report {
    pub fn add(&mut self, key: i64, sample: &Bucket) {
        for row in sample.writers.values() {
            self.written = self.written.saturating_add(row.bytes);
        }
        self.total.merge(sample);
        self.bins.entry(key).or_default().merge(sample);
    }

    pub fn append(&mut self, next: &Self) -> bool {
        // Reserve headroom for unsaved live data when combining multiple files.
        let fits = |a: u64, b: u64| a.saturating_add(b) <= u64::MAX / 2;
        let a = self.total.totals;
        let b = next.total.totals;
        if !fits(self.written, next.written) || !fits(a.disk, b.disk) || !fits(a.monitor, b.monitor)
        {
            return false;
        }
        self.written += next.written;
        self.total.merge(&next.total);
        for (&key, sample) in &next.bins {
            self.bins.entry(key).or_default().merge(sample);
        }
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn file(key: i64, bytes: u64) -> Report {
        let mut report = Report::default();
        let mut b = Bucket::default();
        b.totals.seconds = 2.;
        b.record("Helper", "App", bytes, 100.);
        report.add(key, &b);
        report
    }

    #[test]
    fn excessive_file_does_not_partially_change_report() {
        let mut report = file(1, 10);
        assert!(!report.append(&file(2, u64::MAX)));
        assert_eq!(report.bins.len(), 1);
        assert_eq!(report.written, 10);
        assert!(report.append(&file(1, 5)));
        assert_eq!(report.total.writers["Helper"].bytes, 15);
        assert_eq!(report.bins[&1].apps.as_ref().unwrap()["App"].peak, 5.);
    }
}
