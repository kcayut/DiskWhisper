import CDisk
import Foundation

typealias Timeline = [Int: Bucket]

struct Archive {
    let directory: URL
    static let retention = 90 * 86400

    func save(_ pending: Timeline) throws {
        guard let end = pending.keys.max(), let start = pending.keys.min() else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let destination = directory.appendingPathComponent("\(end)-\(start)-\(UUID()).dwm")
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let encoded = try encoder.encode(pending)
        guard encoded.count <= SavedHistory.maxDecoded else { throw SavedHistory.ReadError.tooLarge }
        let data = try (encoded as NSData).compressed(using: .lzfse)
        guard data.length <= SavedHistory.maxEncoded else { throw SavedHistory.ReadError.tooLarge }
        try (data as Data).write(to: destination, options: .atomic)
    }

    func prune(now: Int) throws {
        for file in try HistoryFile.list(in: directory) {
            guard let span = file.interval, Int(span.end.timeIntervalSince1970) - 300 < now - Self.retention
                else { continue }
            try FileManager.default.removeItem(at: file.url)
        }
    }

    func load(range: Range<Int>) throws -> (Timeline, Int) {
        var result: Timeline = [:]
        var failed = 0
        var sum = Bucket()
        var written: UInt64 = 0
        for file in try HistoryFile.list(in: directory) {
            guard let span = file.interval, Int(span.end.timeIntervalSince1970) > range.lowerBound,
                  Int(span.start.timeIntervalSince1970) < range.upperBound else { continue }
            do {
                let part = try SavedHistory.read(file.url).filter { range.contains($0.key) }
                var batch = Bucket()
                for value in part.values { batch.merge(value) }
                guard sum.appendChecked(batch, written: &written) else { failed += 1; continue }
                for (time, value) in part {
                    result[time, default: Bucket()].merge(value)
                }
            } catch { failed += 1 }
        }
        return (result, failed)
    }
}

final class History {
    let archive: Archive
    private(set) var storage: Storage
    private let core: OpaquePointer
    var hasPending: Bool { dw_history_pending(core) }
    var truncated: Bool { dw_history_truncated(core) }
    private var cachedRange: Range<Int>?
    private var cached: Timeline = [:]
    private var nextCleanup = 0
    private(set) var warning: String?
    private(set) var readWarning: String?

    init(storage: Storage, archive: Archive, now: Int) {
        self.storage = storage
        self.archive = archive
        core = dw_history_new(storage == .balanced, Int64(now))
    }

    deinit { dw_history_free(core) }

    func change(to mode: Storage, now: Int) throws {
        guard mode != storage else { return }
        if storage == .balanced { try flush(now: now) }
        dw_history_configure(core, mode == .balanced, Int64(now))
        storage = mode
    }

    func add(_ value: Bucket, now: Int) {
        add(RustBucket(value), now: now)
    }

    func add(_ value: RustBucket, now: Int) {
        if dw_history_add(core, value.handle, Int64(now)) {
            // Failure keeps the Rust batch intact. flush records the warning.
            _ = try? flush(now: now)
        }
    }

    private static let collect: DWVisit = { raw, stamp, bucket in
        guard let raw, let bucket else { return }
        raw.assumingMemoryBound(to: Timeline.self).pointee[Int(stamp)] = RustBucket.decode(bucket)
    }

    private func batch(now: Int, includeMemory: Bool, range: Range<Int> = Int.min..<Int.max) -> Timeline {
        var values: Timeline = [:]
        withUnsafeMutablePointer(to: &values) { destination in
            dw_history_batch(core, Int64(now), includeMemory, Int64(range.lowerBound), Int64(range.upperBound),
                             destination, Self.collect)
        }
        return values
    }

    // Both calls run on Recorder's serial queue. No additions can race the acknowledgement.
    @discardableResult
    func flush(now: Int, includeMemory: Bool = false) throws -> Bool {
        let batch = batch(now: now, includeMemory: includeMemory)
        guard !batch.isEmpty else { return false }
        do {
            try archive.save(batch)
        } catch {
            warning = "存檔失敗，將保留待存資料。\(error.localizedDescription)"
            throw error
        }
        dw_history_saved(core, Int64(now), includeMemory)
        cachedRange = nil
        warning = nil
        if now >= nextCleanup {
            do {
                try archive.prune(now: now)
                nextCleanup = now + 86400
            } catch { warning = "無法清理舊紀錄。\(error.localizedDescription)" }
        }
        return true
    }

    func unsavedKeys(now: Int) -> Set<Int> {
        var keys = Set<Int>()
        withUnsafeMutablePointer(to: &keys) { destination in
            dw_history_batch(core, Int64(now), true, Int64.min, Int64.max, destination) { raw, stamp, _ in
                _ = raw?.assumingMemoryBound(to: Set<Int>.self).pointee.insert(Int(stamp))
            }
        }
        return keys
    }

    func recent(now: Int) -> Timeline {
        var values: Timeline = [:]
        withUnsafeMutablePointer(to: &values) { destination in
            dw_history_live(core, Int64(now), destination, Self.collect)
        }
        return values
    }

    func day(_ range: Range<Int>, now: Int) -> Timeline {
        if cachedRange != range {
            do {
                let (saved, failures) = try archive.load(range: range)
                cached = saved
                readWarning = failures == 0 ? nil : "無法讀取 \(failures) 個歷史檔案，統計可能不完整。"
            } catch {
                cached = [:]
                readWarning = "無法讀取歷史目錄。\(error.localizedDescription)"
            }
            cachedRange = range
        }
        var result = cached
        for (time, value) in batch(now: now, includeMemory: true, range: range) {
            result[time, default: Bucket()].merge(value)
        }
        return result
    }
}
