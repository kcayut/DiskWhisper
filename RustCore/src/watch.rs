#[derive(Default, Clone, Copy)]
#[repr(C)]
pub struct Watch {
    today: u64,
    high_seconds: f64,
    known: bool,
    over_budget: bool,
    sustained: bool,
    incomplete: bool,
}

// On a new local day, the host supplies an inclusive total (including this sample).
#[no_mangle]
pub extern "C" fn dw_watch_step(
    mut state: Watch,
    budget_gb: u32,
    rate_mb: u32,
    seconds: f64,
    bytes: u64,
    available: bool,
    reset: bool,
    baseline: u64,
    baseline_known: bool,
    incomplete: bool,
) -> Watch {
    if reset {
        state.today = baseline;
        state.known = baseline_known;
        state.incomplete = incomplete;
    } else if budget_gb > 0 && available {
        state.today = state.today.saturating_add(bytes);
        state.known = true;
    }
    state.over_budget =
        budget_gb > 0 && state.known && state.today >= u64::from(budget_gb) * 1_000_000_000;
    state.high_seconds = if available
        && rate_mb > 0
        && seconds.is_finite()
        && seconds > 0.
        && bytes as f64 / seconds >= f64::from(rate_mb) * 1_000_000.
    {
        state.high_seconds + seconds
    } else {
        0.
    };
    state.sustained = state.high_seconds >= 30.;
    state
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn inclusive_day_reset_and_zero() {
        let s = dw_watch_step(
            Watch::default(),
            1,
            0,
            1.,
            10,
            true,
            true,
            999_999_990,
            true,
            true,
        );
        assert!(!s.over_budget && s.incomplete);
        let s = dw_watch_step(s, 1, 0, 1., 10, true, false, 0, false, false);
        assert!(s.over_budget && s.incomplete);
        let s = dw_watch_step(s, 1, 0, 1., 0, true, true, 0, true, false);
        assert!(s.known && !s.over_budget && !s.incomplete);
    }

    #[test]
    fn continuous_threshold_and_gap() {
        let mut s = Watch::default();
        for i in 1..=6 {
            s = dw_watch_step(s, 0, 5, 5., 25_000_000, true, false, 0, false, false);
            assert_eq!(s.sustained, i == 6);
        }
        assert!(!s.known);
        assert!(!dw_watch_step(s, 0, 5, 1., 0, false, false, 0, false, false).sustained);
    }
}
