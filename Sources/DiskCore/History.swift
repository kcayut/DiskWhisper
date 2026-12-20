import CDisk
import Foundation

typealias Timeline = [Int: Bucket]

struct Archive {
    let directory: URL
    var createIfMissing = true
    static let retention = 90 * 86400

    func save(_ pending: Timeline) throws {
        guard let end = pending.keys.max(), let start = pending.keys.min() else { return }
        // Never recreate a disconnected custom volume as a directory on the system drive.
        if createIfMissing {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        }
        let destination = directory.appendingPathComponent("\(end)-\(start)-\(UUID()).dwm")
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let encoded = try encoder.encode(pending)
        let data = try RustArchive.transform(encoded, encode: true)
        try data.write(to: destination, options: .atomic)
    }

    func prune(now: Int) throws {
        for file in try HistoryFile.list(in: directory) {
            guard let span = file.interval, Int(span.end.timeIntervalSince1970) - 300 < now - Self.retention
                else { continue }
            try FileManager.default.removeItem(at: file.url)
        }
    }

    func load(range: Range<Int>, bin: (Int) -> Int = { $0 }) throws -> (Timeline, Int) {
        var failed = 0
        let report = RustReport()
        for file in try HistoryFile.list(in: directory) {
            guard let span = file.interval, Int(span.end.timeIntervalSince1970) > range.lowerBound,
                  Int(span.start.timeIntervalSince1970) < range.upperBound else { continue }
            do {
                let part = try SavedHistory.read(file.url).filter { range.contains($0.key) }
                let file = RustReport()
                for (time, value) in part { file.add(value, at: bin(time)) }
                if !report.append(file) { failed += 1 }
            } catch { failed += 1 }
        }
        return (report.values, failed)
    }
}

final class History {
    private(set) var archive: Archive
    private(set) var storage: Storage
    private let core: OpaquePointer
    var hasPending: Bool { dw_history_pending(core) }
    var truncated: Bool { dw_history_truncated(core) }
    private var cachedRange: Range<Int>?
    private var cached: Timeline = [:]
    private(set) var revision = 0
    private var nextCleanup = 0
    private var limitBytes = 0
    private var retryAfter = 0
    var bufferBytes: Int { dw_history_buffer_bytes(core) }

    func setLimit(bytes: Int, now: Int) {
        limitBytes = max(0, bytes)
        retryAfter = 0
        checkSave(now: now, scheduled: false)
    }

    private func checkSave(now: Int, scheduled: Bool) {
        // Keep the user's limit for other modes, but never auto-flush RAM-only history.
        guard storage != .ramOnly else { return }
        let reached = limitBytes > 0 && bufferBytes >= limitBytes
        guard scheduled || (reached && now >= retryAfter) else { return }
        // Balanced checkpoints normally exclude RAM. A user-set threshold covers both.
        do { try flush(now: now, includeMemory: reached) }
        catch { retryAfter = now + 300 }
    }
    private(set) var warning: HistoryWarning?
    private(set) var readWarning: HistoryWarning?

    init(storage: Storage, archive: Archive, now: Int) {
        self.storage = storage
        self.archive = archive
        core = dw_history_new(storage == .balanced, Int64(now))
    }

    deinit { dw_history_free(core) }

    func switchArchive(to newArchive: Archive) {
        // Retain both Rust queues. Only on-disk data belongs to a specific directory.
        archive = newArchive
        revision += 1
        cachedRange = nil
        cached = [:]
        readWarning = nil
        warning = nil
        nextCleanup = 0
        retryAfter = 0
    }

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
        let due = withExtendedLifetime(value) { dw_history_add(core, value.handle, Int64(now)) }
        checkSave(now: now, scheduled: due)
    }

    private func batch(now: Int, includeMemory: Bool, range: Range<Int> = Int.min..<Int.max) -> Timeline {
        var values: Timeline = [:]
        withUnsafeMutablePointer(to: &values) { destination in
            dw_history_batch(core, Int64(now), includeMemory, Int64(range.lowerBound), Int64(range.upperBound),
                             destination, RustBucket.collect)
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
            warning = .save(error.localizedDescription)
            throw error
        }
        dw_history_saved(core, Int64(now), includeMemory)
        revision += 1
        retryAfter = 0
        cachedRange = nil
        warning = nil
        if now >= nextCleanup {
            do {
                try archive.prune(now: now)
                nextCleanup = now + 86400
            } catch { warning = .cleanup(error.localizedDescription) }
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
            dw_history_live(core, Int64(now), destination, RustBucket.collect)
        }
        return values
    }

    func rolling(_ window: RecentWindow, now: Int, saved: Timeline) -> Timeline {
        let lower = window.lowerBound(at: now)
        if !window.usesArchives { return recent(now: now).filter { $0.key >= lower } }
        // Never add the raw live samples again. Each is also in one of the two
        // queues or in an acknowledged file, including during a mid-bin flush.
        var result: Timeline = [:]
        for (time, value) in saved where time >= lower && time <= now {
            result[window.bin(time), default: Bucket()].merge(value)
        }
        let pending = RustReport()
        pending.addBuffered(core, now: now, from: lower, step: window.step)
        for (time, value) in pending.values {
            result[time, default: Bucket()].merge(value)
        }
        return result
    }

    func day(_ range: Range<Int>, now: Int) -> Timeline {
        if cachedRange != range {
            do {
                let (saved, failures) = try archive.load(range: range)
                cached = saved
                readWarning = failures == 0 ? nil : .unreadable(failures)
            } catch {
                cached = [:]
                readWarning = .directory(error.localizedDescription)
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

public enum HistoryWarning {
    case save(String), cleanup(String), unreadable(Int), directory(String), truncated
}
