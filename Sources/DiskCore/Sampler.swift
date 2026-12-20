import CDisk
import Foundation

public enum Detail: String, CaseIterable {
    case standard = "一般", detailed = "詳細"
    public var interval: Double { self == .standard ? 5 : 1 }
}
public enum Storage: String, CaseIterable {
    case ramOnly = "純 RAM", memory = "極低寫入", balanced = "平衡"
}

struct Identity: Hashable {
    var pid: Int32
    var start: UInt64
}

struct Snapshot {
    var time: Date
    var listed: Int
    var entries: [DMProcess]
    var processes: [Identity: UInt64] {
        Dictionary(entries.map { (Identity(pid: $0.pid, start: $0.start), $0.written) },
                   uniquingKeysWith: { _, last in last })
    }
    var device: DWDevice { DWDevice(id: diskID ?? 0, bytes: bytes, known: diskID != nil) }
    var diskID: UInt64?
    var bytes: UInt64
}

extension Snapshot {
    init(time: Date, listed: Int, processes: [Identity: UInt64], diskID: UInt64?, bytes: UInt64) {
        self.init(time: time, listed: listed, entries: processes.map {
            DMProcess(pid: $0.key.pid, start: $0.key.start, written: $0.value)
        }, diskID: diskID, bytes: bytes)
    }
}

public struct Writer: Codable {
    public var bytes: UInt64 = 0
    public var peak: Double = 0
    public var peakTime: Date = .distantPast
    public var active: Double = 0
    mutating func merge(_ other: Writer) {
        bytes += other.bytes
        active += other.active
        if other.peak > peak {
            peak = other.peak
            peakTime = other.peakTime
        }
    }
}

public struct Bucket: Codable {
    public var disk: UInt64?
    public var monitor: UInt64 = 0
    public var writers: [String: Writer] = [:]
    // Older archives only know process names. Never guess historical parentage.
    var applications: [String: Writer]?
    public var grouped: Bucket {
        var result = self
        result.writers = applications ?? writers
        return result
    }
    public var seconds: Double = 0
    public var samples = 0
    public var detailed = 0
    public init() {}
    public mutating func merge(_ other: Bucket) {
        if let bytes = other.disk { disk = (disk ?? 0) + bytes }
        monitor += other.monitor
        seconds += other.seconds
        samples += other.samples
        detailed += other.detailed
        if applications != nil || other.applications != nil {
            if applications == nil { applications = writers }
            for (name, writer) in other.applications ?? other.writers {
                applications?[name, default: Writer()].merge(writer)
            }
        }
        for (name, writer) in other.writers {
            writers[name, default: Writer()].merge(writer)
        }
    }
}

final class Sampler {
    private var buffer = [DMProcess](repeating: DMProcess(), count: 8192)
    private var names: [Identity: (String, String)] = [:]
    static func application(_ path: String, fallback: String) -> String {
        for part in path.split(separator: "/") where part.hasSuffix(".app") && part.count > 4 {
            return String(part.dropLast(4))
        }
        return fallback
    }
    private let ownPID = getpid()

    func read() -> Snapshot {
        var count: Int32 = 0
        let n = dm_processes(&buffer, 8192, &count)
        var bytes: UInt64 = 0, disk: UInt64 = 0
        let found = dm_disk0(&bytes, &disk)
        return Snapshot(time: Date(), listed: Int(count), entries: Array(buffer.prefix(Int(n))),
                        diskID: found ? disk : nil, bytes: bytes)
    }

    func name(_ id: Identity) -> (String, String) {
        if id.pid == ownPID { return ("DiskWhisper", "DiskWhisper") }
        if let cached = names[id] { return cached }
        var text = [CChar](repeating: 0, count: 256)
        let process = dm_name(id.pid, &text, 256) > 0 ? String(cString: text) : "PID \(id.pid)"
        var path = [CChar](repeating: 0, count: 4096)
        let app = dm_executable(id.pid, &path, 4096) > 0
            ? Self.application(String(cString: path), fallback: process) : process
        let result = (process, app)
        names[id] = result
        return result
    }

    func sample(from previous: Snapshot, to now: Snapshot, detail: Detail) -> RustBucket? {
        var changes = now.entries
        let raw = previous.entries.withUnsafeBufferPointer { old in
            changes.withUnsafeMutableBufferPointer { current in
                dw_difference(old.baseAddress, old.count, current.baseAddress, current.count,
                              previous.device, now.device, now.time.timeIntervalSince(previous.time),
                              detail == .detailed, ownPID)
            }
        }
        guard let raw else { return nil }
        let bucket = RustBucket(owned: raw)
        for entry in changes where entry.written > 0 {
            let (process, application) = name(Identity(pid: entry.pid, start: entry.start))
            dw_record(bucket.handle, process, application, entry.written, now.time.timeIntervalSinceReferenceDate)
        }
        if names.count > 1024 { names.removeAll() }
        return bucket
    }

    func delta(from previous: Snapshot, to now: Snapshot, detail: Detail) -> Bucket? {
        sample(from: previous, to: now, detail: detail)?.value
    }
}
