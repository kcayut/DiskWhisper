import CDisk
import Foundation

public struct FileActivity: Sendable, Identifiable {
    public let id: String
    public let changed: Bool

    struct Stamp: Equatable {
        let modified, nanos, size: Int64
    }

    static func snapshot(_ targets: [Identity]) -> [String: Stamp] {
        var files = [DMFile](repeating: DMFile(), count: 128)
        var result: [String: Stamp] = [:]
        for target in targets.prefix(32) {
            if Task.isCancelled { break }
            let count = dm_writable(target.pid, target.start, &files, 128)
            for var file in files.prefix(Int(count)) {
                let path = withUnsafeBytes(of: &file.path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
                result[path] = Stamp(modified: file.modified, nanos: file.nanos, size: file.size)
            }
        }
        return result
    }

    public static func inspect(process: String) async throws -> [FileActivity] {
        let sampler = Sampler()
        let targets = sampler.read().processes.keys.filter { sampler.name($0).0 == process }
        let first = snapshot(targets)
        try await Task.sleep(for: .seconds(2))
        let last = snapshot(targets)
        return last.map { path, stamp in
            Self(id: path, changed: first[path].map { $0 != stamp } ?? false)
        }.sorted { $0.changed == $1.changed ? $0.id < $1.id : $0.changed }
    }
}
