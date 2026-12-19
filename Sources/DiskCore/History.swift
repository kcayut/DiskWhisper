import Foundation

typealias Timeline = [Int: Bucket]

struct Archive {
    let directory: URL
    static let retention = 90 * 86400

    private func files() throws -> [(URL, Int)] {
        guard FileManager.default.fileExists(atPath: directory.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            .compactMap { url in
                guard url.pathExtension == "dwm",
                      let stamp = Int(url.lastPathComponent.prefix(while: { $0.isNumber })),
                      url.lastPathComponent.hasPrefix("\(stamp)-") else { return nil }
                return (url, stamp)
            }
    }

    func save(_ pending: Timeline) throws {
        guard let end = pending.keys.max(), let start = pending.keys.min() else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        let destination = directory.appendingPathComponent("\(end)-\(start)-\(UUID()).dwm")
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let data = try (encoder.encode(pending) as NSData).compressed(using: .lzfse)
        try (data as Data).write(to: destination, options: .atomic)
    }

    func prune(now: Int) throws {
        for (file, end) in try files() where end < now - Self.retention {
            // Only remove files with the app's own naming scheme.
            let stem = file.deletingPathExtension().lastPathComponent
            guard UUID(uuidString: String(stem.suffix(36))) != nil else { continue }
            try FileManager.default.removeItem(at: file)
        }
    }

    func load(range: Range<Int>) throws -> (Timeline, Int) {
        var result: Timeline = [:]
        var failed = 0
        for (file, end) in try files() where end >= range.lowerBound {
            let fields = file.lastPathComponent.split(separator: "-")
            guard fields.count >= 3, let start = Int(fields[1]), start < range.upperBound else { continue }
            do {
                let contents = try (Data(contentsOf: file) as NSData).decompressed(using: .lzfse)
                let part = try PropertyListDecoder().decode(Timeline.self, from: contents as Data)
                for (time, value) in part where range.contains(time) {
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
    private(set) var pending: Timeline = [:]
    private var memory: Timeline = [:]
    private var live: Timeline = [:]
    private var cachedRange: Range<Int>?
    private var cached: Timeline = [:]
    private var nextSave: Int
    private var nextCleanup = 0
    private var nextSweep = 0
    private(set) var warning: String?
    private(set) var readWarning: String?
    private(set) var truncated = false

    init(storage: Storage, archive: Archive, now: Int) {
        self.storage = storage
        self.archive = archive
        nextSave = now + 1800
    }

    func change(to mode: Storage, now: Int) throws {
        guard mode != storage else { return }
        if storage == .balanced { try flush(now: now) }
        storage = mode
        nextSave = now + 1800
    }

    func add(_ value: Bucket, now: Int) {
        let key = now / 300 * 300
        live[now, default: Bucket()].merge(value)
        if storage == .memory {
            memory[key, default: Bucket()].merge(value)
        } else {
            pending[key, default: Bucket()].merge(value)
            if now >= nextSave {
                do { try flush(now: now) }
                catch { nextSave = now + 1800 }
            }
        }
        if now >= nextSweep || now < nextSweep - 30 {
            live = live.filter { $0.key > now - 900 && $0.key <= now }
            memory = memory.filter { $0.key > now - 86400 && $0.key <= now }
            nextSweep = now + 30
        }
        if pending.count > 288, let oldest = pending.keys.min() {
            pending.removeValue(forKey: oldest)
            truncated = true
        }
    }

    // Only an explicit save or an opted-in exit may include RAM-only intervals.
    @discardableResult
    func flush(now: Int, includeMemory: Bool = false) throws -> Bool {
        var batch = pending
        if includeMemory {
            for (time, bucket) in memory where time > now - 86400 {
                batch[time, default: Bucket()].merge(bucket)
            }
        }
        guard !batch.isEmpty else { return false }
        do {
            try archive.save(batch)
        } catch {
            warning = "存檔失敗，將保留待存資料。\(error.localizedDescription)"
            throw error
        }
        if includeMemory { memory.removeAll() }
        pending.removeAll()
        cachedRange = nil
        nextSave = now + 1800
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
        Set(memory.keys.filter { $0 > now - 86400 && $0 <= now }).union(pending.keys)
    }

    func recent(now: Int) -> Timeline {
        live.filter { $0.key > now - 900 && $0.key <= now }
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
        for (time, value) in memory where range.contains(time) && time > now - 86400 {
            result[time, default: Bucket()].merge(value)
        }
        for (time, value) in pending where range.contains(time) {
            result[time, default: Bucket()].merge(value)
        }
        return result
    }
}
