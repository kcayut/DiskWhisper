import CDisk
import Foundation

public enum Detail: String, CaseIterable {
    case standard = "一般", detailed = "詳細"
    public var interval: Double { self == .standard ? 5 : 1 }
}
public enum Storage: String, CaseIterable {
    case memory = "極低寫入", balanced = "平衡"
}

struct Identity: Hashable {
    var pid: Int32
    var start: UInt64
}

struct Snapshot {
    var time: Date
    var listed: Int
    var processes: [Identity: UInt64]
    var diskID: UInt64?
    var bytes: UInt64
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
        var processes = [Identity: UInt64](minimumCapacity: Int(n))
        for i in 0..<Int(n) {
            let entry = buffer[i]
            processes[Identity(pid: entry.pid, start: entry.start)] = entry.written
        }
        var bytes: UInt64 = 0, disk: UInt64 = 0
        let found = dm_disk0(&bytes, &disk)
        return Snapshot(time: Date(), listed: Int(count), processes: processes,
                        diskID: found ? disk : nil, bytes: bytes)
    }

    private func name(_ id: Identity) -> (String, String) {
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

    func delta(from previous: Snapshot, to now: Snapshot, detail: Detail) -> Bucket? {
        let seconds = now.time.timeIntervalSince(previous.time)
        // Rebaseline after sleep and clock changes instead of attributing a long gap to one spike.
        guard seconds > 0, seconds <= max(10, detail.interval * 3) else { return nil }
        var bucket = Bucket()
        bucket.seconds = seconds
        bucket.samples = 1
        bucket.detailed = detail == .detailed ? 1 : 0
        if now.diskID != nil, now.diskID == previous.diskID, now.bytes >= previous.bytes {
            bucket.disk = now.bytes - previous.bytes
        }
        var totals: [String: UInt64] = [:]
        var apps: [String: UInt64] = [:]
        for (id, written) in now.processes {
            guard let last = previous.processes[id], written > last else { continue }
            let bytes = written - last
            if id.pid == ownPID { bucket.monitor = bytes }
            let (process, application) = name(id)
            totals[process, default: 0] += bytes
            apps[application, default: 0] += bytes
        }
        func record(_ count: UInt64) -> Writer {
            Writer(bytes: count, peak: Double(count) / seconds, peakTime: now.time, active: seconds)
        }
        bucket.writers = totals.mapValues(record)
        if totals != apps { bucket.applications = apps.mapValues(record) }
        if names.count > 1024 { names.removeAll() }
        return bucket
    }
}
