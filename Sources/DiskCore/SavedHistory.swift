import Foundation
import Compression

public struct HistoryFile: Identifiable, Sendable {
    public let url: URL
    public let modified: Date
    public let size: Int
    public let interval: DateInterval?
    public var id: URL { url }

    public static func list(in directory: URL) throws -> [Self] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        let urls = try FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles])
        return try urls.compactMap { url -> Self? in
            guard url.pathExtension.lowercased() == "dwm" else { return nil }
            let info = try url.resourceValues(forKeys: keys)
            guard info.isRegularFile == true else { return nil }
            let fields = url.deletingPathExtension().lastPathComponent.split(separator: "-", maxSplits: 2, omittingEmptySubsequences: false)
            var interval: DateInterval?
            if fields.count == 3, UUID(uuidString: String(fields[2])) != nil,
               let start = Int(fields[1]), let end = Int(fields[0]), start >= 0, start <= end, end < 253402300500,
               url.lastPathComponent.hasPrefix("\(end)-\(start)-"), start % 300 == 0, end % 300 == 0 {
                interval = DateInterval(start: Date(timeIntervalSince1970: Double(start)),
                                        end: Date(timeIntervalSince1970: Double(end + 300)))
            }
            return Self(url: url, modified: info.contentModificationDate ?? .distantPast,
                        size: info.fileSize ?? 0, interval: interval)
        }.sorted {
            $0.modified == $1.modified ? $0.url.lastPathComponent < $1.url.lastPathComponent : $0.modified > $1.modified
        }
    }
}

public struct SavedHistory {
    public let url: URL
    public let timeline: [Int: Bucket]
    public let interval: DateInterval

    public init(contentsOf url: URL) throws {
        let timeline = try Self.read(url)
        guard let first = timeline.keys.min(), let last = timeline.keys.max() else { throw ReadError.invalid }
        self.url = url
        self.timeline = timeline
        interval = DateInterval(start: Date(timeIntervalSince1970: Double(first)),
                                end: Date(timeIntervalSince1970: Double(last + 300)))
    }

    static let maxEncoded = 16 * 1024 * 1024
    static let maxDecoded = 2 * maxEncoded

    enum ReadError: LocalizedError {
        case invalid, tooLarge

        var errorDescription: String? {
            switch self {
            case .invalid: return "檔案內容無效或格式不相容，請選擇監視器儲存的 .dwm 檔案。"
            case .tooLarge: return "檔案超過讀取上限（壓縮後 16 MiB，解壓後 32 MiB）。"
            }
        }
    }

    // Apply identical bounds to user-selected files and the local history.
    static func read(_ url: URL) throws -> Timeline {
        let limit = maxEncoded
        let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard info.isRegularFile == true else { throw ReadError.invalid }
        guard let size = info.fileSize, size <= limit else { throw ReadError.tooLarge }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard !data.isEmpty, data.count <= limit else { throw ReadError.invalid }
        var capacity = min(maxDecoded + 1, max(8192, data.count * 4))
        while true {
            var decoded = Data(count: capacity)
            let length = decoded.withUnsafeMutableBytes { output in
                data.withUnsafeBytes { input in
                    compression_decode_buffer(output.bindMemory(to: UInt8.self).baseAddress!, capacity,
                                              input.bindMemory(to: UInt8.self).baseAddress!, input.count,
                                              nil, COMPRESSION_LZFSE)
                }
            }
            guard length > 0 else { throw ReadError.invalid }
            if length == capacity {
                guard capacity <= maxDecoded else { throw ReadError.tooLarge }
                capacity = min(maxDecoded + 1, capacity * 2)
                continue
            }
            decoded.count = length
            guard let parts = try? PropertyListDecoder().decode(Timeline.self, from: decoded),
                  let first = parts.keys.min(), let last = parts.keys.max(),
                  first >= 0, last < 253402300500 else { throw ReadError.invalid }
            var disk: UInt64 = 0, own: UInt64 = 0, total: UInt64 = 0
            for (time, bucket) in parts {
                guard time % 300 == 0, (0...86400).contains(bucket.seconds),
                      (0...1_000_000).contains(bucket.samples), (0...bucket.samples).contains(bucket.detailed),
                      !disk.addingReportingOverflow(bucket.disk ?? 0).overflow,
                      !own.addingReportingOverflow(bucket.monitor).overflow else { throw ReadError.invalid }
                disk += bucket.disk ?? 0
                own += bucket.monitor
                let before = total
                for value in bucket.writers.values {
                    guard (0...bucket.seconds).contains(value.active),
                          value.peak >= 0, value.peak < Double(UInt64.max),
                          value.peakTime.timeIntervalSince1970.isFinite,
                          !total.addingReportingOverflow(value.bytes).overflow else { throw ReadError.invalid }
                    total += value.bytes
                }
                if let apps = bucket.applications {
                    var remaining = total - before
                    for value in apps.values {
                        guard (0...bucket.seconds).contains(value.active),
                              value.peak >= 0, value.peak < Double(UInt64.max),
                              value.peakTime.timeIntervalSince1970.isFinite,
                              value.bytes <= remaining else { throw ReadError.invalid }
                        remaining -= value.bytes
                    }
                    guard remaining == 0 else { throw ReadError.invalid }
                }
            }
            return parts
        }
    }
}

/// A read-only snapshot. Loading never adds to the recorder's unsaved samples.
public struct HistorySnapshot: Identifiable {
    public let id = UUID()
    public let file: URL?
    public let dates: [Int]
    public let values: [Int: Bucket]
    public let total: Bucket
    public let step: Int // zero denotes local calendar days, including daylight-saving transitions
    public let fileCount: Int
    public let failed: Int

    public var recordedDays: Int { values.values.filter { $0.disk != nil }.count }
    public var dailyAverage: UInt64? {
        guard file == nil, let bytes = total.disk, recordedDays > 0 else { return nil }
        return bytes / UInt64(recordedDays)
    }
    public var busiestDay: Int? {
        guard file == nil else { return nil }
        return dates.filter { values[$0]?.disk != nil }.max { (values[$0]?.disk ?? 0) < (values[$1]?.disk ?? 0) }
    }

    public init(file url: URL) throws {
        let source = try SavedHistory(contentsOf: url)
        let start = Int(source.interval.start.timeIntervalSince1970)
        let end = Int(source.interval.end.timeIntervalSince1970)
        let span = end - start
        let hoursPerSlot = (span + 48 * 3600 - 1) / (48 * 3600)
        let interval = [300, 600, 900, 1800, 3600].first { span <= $0 * 48 } ?? hoursPerSlot * 3600
        var buckets: [Int: Bucket] = [:]
        var sum = Bucket()
        for key in source.timeline.keys.sorted() {
            guard let part = source.timeline[key] else { continue }
            buckets[start + (key - start) / interval * interval, default: Bucket()].merge(part)
            sum.merge(part)
        }
        file = url
        fileCount = 1
        failed = 0
        values = buckets
        total = sum
        dates = Array(stride(from: start, to: end, by: interval))
        step = interval
    }

    public enum LoadError: LocalizedError {
        case range, empty, damaged
        public var errorDescription: String? {
            switch self {
            case .range: return "請選擇依序排列、最多 90 天的日期範圍。"
            case .empty: return "這段期間沒有已存檔的紀錄。若要納入目前的取樣，請先按「立即儲存」。"
            case .damaged: return "這段期間的紀錄無法讀取，請確認檔案是否完整。"
            }
        }
    }

    public init(directory: URL, from: Date, through: Date, calendar: Calendar = .current) throws {
        let begin = calendar.startOfDay(for: from)
        let last = calendar.startOfDay(for: through)
        guard let distance = calendar.dateComponents([.day], from: begin, to: last).day,
              (0..<90).contains(distance), let end = calendar.date(byAdding: .day, value: 1, to: last)
        else { throw LoadError.range }
        let range = Int(begin.timeIntervalSince1970)..<Int(end.timeIntervalSince1970)
        dates = (0...distance).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: begin).map { Int($0.timeIntervalSince1970) }
        }
        var buckets: [Int: Bucket] = [:]
        var sum = Bucket()
        var count = 0, skipped = 0
        var writerTotal: UInt64 = 0
        for entry in try HistoryFile.list(in: directory) {
            try Task.checkCancellation()
            // Count only batches named by the recorder. Renamed backups can be opened individually.
            guard let span = entry.interval, span.start < end, span.end > begin else { continue }
            do {
                let parts = try SavedHistory.read(entry.url)
                let keys = parts.keys.filter(range.contains).sorted()
                guard !keys.isEmpty else { continue }
                var batch = Bucket()
                for key in keys { if let value = parts[key] { batch.merge(value) } }
                guard sum.appendChecked(batch, written: &writerTotal) else { skipped += 1; continue }
                for time in keys {
                    let day = calendar.startOfDay(for: Date(timeIntervalSince1970: Double(time)))
                    if let part = parts[time] {
                        buckets[Int(day.timeIntervalSince1970), default: Bucket()].merge(part)
                    }
                }
                count += 1
            } catch { skipped += 1 }
        }
        guard count > 0 else { throw skipped > 0 ? LoadError.damaged : LoadError.empty }
        values = buckets
        total = sum
        step = 0
        file = nil
        fileCount = count
        failed = skipped
    }
}

extension Bucket {
    // Individual archives are validated before merging. Reject sums that cannot
    // be represented and leave room for the active day's pending samples.
    mutating func appendChecked(_ batch: Bucket, written: inout UInt64) -> Bool {
        let count = batch.writers.values.reduce(UInt64(0)) { $0 + $1.bytes }
        let ceiling = UInt64.max / 2
        guard count <= ceiling - written, (batch.disk ?? 0) <= ceiling - (disk ?? 0),
              batch.monitor <= ceiling - monitor else { return false }
        written += count
        merge(batch)
        return true
    }
}
