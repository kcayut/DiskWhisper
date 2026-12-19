import CDisk
import Foundation

public struct DriveReading: Identifiable, Sendable {
    public let number: Int
    public let id: UInt64
    public let count: UInt64

    public func change(since previous: DriveReading?) -> UInt64? {
        guard let previous, previous.id == id, previous.number == number, count >= previous.count
            else { return nil }
        return count - previous.count
    }

    public static func read() -> [Self] {
        var storage = [DMDrive](repeating: DMDrive(), count: 64)
        let n = dm_drives(&storage, 64)
        return storage.prefix(Int(n)).map {
            Self(number: Int($0.number), id: $0.identity, count: $0.written)
        }.sorted { $0.number < $1.number }
    }
}

public struct SSDHealth: Sendable {
    public let passed: Bool?
    public let used: Int?
    public let temperature: Int?
    public let spare: Int?

    init(data: Data) throws {
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        let health = root?["nvme_smart_health_information_log"] as? [String: Any]
        passed = (root?["smart_status"] as? [String: Any])?["passed"] as? Bool
        used = health?["percentage_used"] as? Int
        temperature = health?["temperature"] as? Int
        spare = health?["available_spare"] as? Int
        if passed == nil && used == nil && temperature == nil && spare == nil {
            throw CocoaError(.fileReadUnknown)
        }
    }

    public static var tool: String? {
        ["/opt/homebrew/bin/smartctl", "/usr/local/bin/smartctl", "/usr/local/sbin/smartctl"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    public static func read() throws -> Self {
        guard let tool else { throw CocoaError(.fileNoSuchFile) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = ["-j", "-H", "-A", "/dev/disk0"]
        process.standardError = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        try process.run()
        let timeout = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 12, execute: timeout)
        defer { timeout.cancel() }
        let data = try pipe.fileHandleForReading.readToEnd() ?? Data()
        process.waitUntilExit()
        // A non-zero exit can represent a legitimate SMART warning.
        return try Self(data: data)
    }
}
