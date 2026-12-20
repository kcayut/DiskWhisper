import CDisk
import Foundation

enum RustArchive {
    static func transform(_ data: Data, encode: Bool) throws -> Data {
        var output = Data()
        let status = withUnsafeMutablePointer(to: &output) { destination in
            data.withUnsafeBytes { input in
                dw_lzfse(input.bindMemory(to: UInt8.self).baseAddress, data.count, encode, destination) {
                    raw, bytes, count in
                    guard let raw, let bytes else { return }
                    raw.assumingMemoryBound(to: Data.self).pointee = Data(bytes: bytes, count: count)
                }
            }
        }
        if status == 2 { throw SavedHistory.ReadError.tooLarge }
        guard status == 0, !output.isEmpty else { throw SavedHistory.ReadError.invalid }
        return output
    }
}

final class RustReport {
    private let handle: OpaquePointer = dw_report_new()
    deinit { dw_report_free(handle) }

    func add(_ value: Bucket, at time: Int) {
        let sample = RustBucket(value)
        withExtendedLifetime(sample) { dw_report_add(handle, Int64(time), sample.handle) }
    }

    func addBuffered(_ history: OpaquePointer, now: Int, from: Int, step: Int) {
        dw_report_buffered(handle, history, Int64(now), Int64(from), Int64(step))
    }

    func append(_ file: RustReport) -> Bool {
        guard file !== self else { return false }
        return withExtendedLifetime(file) { dw_report_append(handle, file.handle) }
    }

    var total: Bucket {
        withExtendedLifetime(self) { RustBucket.decode(dw_report_total(handle)) }
    }

    var values: Timeline {
        var timeline: Timeline = [:]
        withUnsafeMutablePointer(to: &timeline) { destination in
            dw_report_bins(handle, destination, RustBucket.collect)
        }
        return timeline
    }
}
