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
    private var highSeconds = 0.0
    private(set) var status = WriteStatus()

    init(budgetGB: Int, rateMB: Int) {
        self.budgetGB = min(max(budgetGB, 0), 100_000)
        self.rateMB = min(max(rateMB, 0), 100_000)
    }

    // Called after the sample enters History. Reload only on activation or a new local day.
    mutating func update(at date: Date, sample: Bucket?, calendar: Calendar = .current,
                         load: (Range<Int>) -> (UInt64?, Bool)) {
        if budgetGB > 0, let day = calendar.dateInterval(of: .day, for: date) {
            if period != day {
                let range = Int(day.start.timeIntervalSince1970)..<Int(day.end.timeIntervalSince1970)
                (status.today, status.incomplete) = load(range)
                period = day
            } else if let count = sample?.disk {
                status.today = (status.today ?? 0) + count
            }
            status.overBudget = (status.today ?? 0) >= UInt64(budgetGB) * 1_000_000_000
        }
        if rateMB > 0, let sample, let disk = sample.disk, sample.seconds > 0,
           Double(disk) / sample.seconds >= Double(rateMB) * 1_000_000 {
            highSeconds += sample.seconds
        } else {
            highSeconds = 0
        }
        status.sustained = highSeconds >= 30
    }
}
