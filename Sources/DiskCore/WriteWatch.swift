import CDisk
import Foundation

public struct WriteStatus: Equatable {
    public var today: UInt64?
    public var overBudget = false
    public var sustained = false
    public var incomplete = false
    public var warning: Bool { overBudget || sustained }
    public init() {}
}

struct WriteWatch {
    let budgetGB: Int
    let rateMB: Int
    private var period: DateInterval?
    private var state = DWWatch()
    private(set) var status = WriteStatus()

    init(budgetGB: Int, rateMB: Int) {
        self.budgetGB = min(max(budgetGB, 0), 100_000)
        self.rateMB = min(max(rateMB, 0), 100_000)
    }

    // Called after the sample enters History. Reload only on activation or a new local day.
    mutating func update(at date: Date, sample: Bucket?, calendar: Calendar = .current,
                         load: (Range<Int>) -> (UInt64?, Bool)) {
        var baseline: (UInt64?, Bool)?
        if budgetGB > 0, let day = calendar.dateInterval(of: .day, for: date), period != day {
            baseline = load(Int(day.start.timeIntervalSince1970)..<Int(day.end.timeIntervalSince1970))
            period = day
        }
        state = dw_watch_step(state, UInt32(budgetGB), UInt32(rateMB), sample?.seconds ?? 0,
                              sample?.disk ?? 0, sample?.disk != nil, baseline != nil,
                              baseline?.0 ?? 0, baseline?.0 != nil, baseline?.1 ?? false)
        status.today = state.known ? state.today : nil
        status.overBudget = state.over_budget
        status.sustained = state.sustained
        status.incomplete = state.incomplete
    }
}
