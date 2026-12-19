import Foundation
import DiskCore

typealias ProcessRow = Dictionary<String, Writer>.Element

struct ProcessOrder {
    enum Column: String, CaseIterable {
        case name = "程序名稱", bytes = "寫入量", peak = "取樣尖峰", time = "尖峰時間", activity = "活躍占比"
    }

    var column: Column = .bytes
    var ascending = false

    mutating func select(_ next: Column) {
        ascending = next == column ? !ascending : next == .name
        column = next
    }

    func precedes(_ a: ProcessRow, _ b: ProcessRow) -> Bool {
        // Resolve ties by name, independently of the direction and dictionary iteration order.
        func compare<T: Comparable>(_ lhs: T, _ rhs: T) -> Bool {
            if lhs == rhs { return a.key < b.key }
            return ascending ? lhs < rhs : lhs > rhs
        }
        switch column {
        case .name:
            let order = a.key.localizedStandardCompare(b.key)
            if order == .orderedSame { return a.key < b.key }
            return order == (ascending ? .orderedAscending : .orderedDescending)
        case .bytes: return compare(a.value.bytes, b.value.bytes)
        case .peak: return compare(a.value.peak, b.value.peak)
        case .time: return compare(a.value.peakTime, b.value.peakTime)
        // Every writer in a bucket has the same denominator.
        case .activity: return compare(a.value.active, b.value.active)
        }
    }
}

enum SizeUnit: String, CaseIterable {
    case bytes = "B", kb = "KB", mb = "MB", gb = "GB"

    var factor: Double {
        switch self {
        case .bytes: return 1
        case .kb: return 1_000
        case .mb: return 1_000_000
        case .gb: return 1_000_000_000
        }
    }
}

struct RangeInput {
    var lower = ""
    var upper = ""

    var isActive: Bool { !lower.trimmed.isEmpty || !upper.trimmed.isEmpty }

    func range(scale: Double = 1, ceiling: Double = .greatestFiniteMagnitude) -> ClosedRange<Double>? {
        let minimum = lower.trimmed.isEmpty ? 0 : (Double(lower.trimmed) ?? .nan) * scale
        let maximum = upper.trimmed.isEmpty ? ceiling : (Double(upper.trimmed) ?? .nan) * scale
        guard minimum >= 0, minimum <= maximum, maximum <= ceiling else { return nil }
        return minimum...maximum
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var terms: [String] {
        split { $0 == "," || $0 == "，" }.map { String($0).trimmed }.filter { !$0.isEmpty }
    }
}

struct ProcessFilters {
    var query = ""
    var excluded = ""
    var volume = RangeInput()
    var volumeUnit = SizeUnit.mb
    var peak = RangeInput()
    var peakUnit = SizeUnit.mb
    var activity = RangeInput()

    var advancedCount: Int {
        [!excluded.terms.isEmpty, volume.isActive, peak.isActive, activity.isActive].filter { $0 }.count
    }
    var active: Bool { advancedCount > 0 || !query.terms.isEmpty }

    var error: String? {
        if volume.range(scale: volumeUnit.factor) == nil { return "請檢查寫入量範圍，下限須為非負數且不超過上限。" }
        if peak.range(scale: peakUnit.factor) == nil { return "請檢查尖峰速率範圍，下限須為非負數且不超過上限。" }
        if activity.range(ceiling: 100) == nil { return "活躍占比須介於 0 至 100，下限不可超過上限。" }
        return nil
    }

    func rows(in data: Bucket, order: ProcessOrder) -> [ProcessRow] {
        guard let bytes = volume.range(scale: volumeUnit.factor),
              let speed = peak.range(scale: peakUnit.factor),
              let percent = activity.range(ceiling: 100) else { return [] }
        let included = query.terms
        let ignored = excluded.terms
        return data.writers.filter { name, writer in
            let share = data.seconds > 0 ? min(100, writer.active / data.seconds * 100) : 0
            return (included.isEmpty || included.contains(where: name.localizedCaseInsensitiveContains))
                && !ignored.contains(where: name.localizedCaseInsensitiveContains)
                && bytes.contains(Double(writer.bytes))
                && speed.contains(writer.peak)
                && percent.contains(share)
        }.sorted(by: order.precedes)
    }
}
