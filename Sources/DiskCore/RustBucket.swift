import CDisk
import Foundation

// Unique owner of one native sample. Borrowed pointers from history never use this initializer.
final class RustBucket {
    let handle: OpaquePointer
    init(owned handle: OpaquePointer) { self.handle = handle }
    deinit { dw_bucket_free(handle) }

    static func decode(_ handle: OpaquePointer) -> Bucket {
        let totals = dw_totals(handle)
        var result = Bucket()
        result.disk = totals.has_disk ? totals.disk : nil
        result.monitor = totals.monitor
        result.seconds = totals.seconds
        result.samples = Int(totals.samples)
        result.detailed = Int(totals.detailed)
        // Rust visits synchronously, so the pointer and UTF-8 buffer never escape this scope.
        withUnsafeMutablePointer(to: &result) { destination in
            dw_rows(handle, destination) { raw, grouped, text, count, row in
                guard let raw, let text else { return }
                let bucket = raw.assumingMemoryBound(to: Bucket.self)
                let name = String(decoding: UnsafeBufferPointer(start: text, count: count), as: UTF8.self)
                let writer = Writer(bytes: row.bytes, peak: row.peak,
                                    peakTime: Date(timeIntervalSinceReferenceDate: row.peak_time), active: row.active)
                if grouped {
                    if bucket.pointee.applications == nil { bucket.pointee.applications = [:] }
                    bucket.pointee.applications?[name] = writer
                } else {
                    bucket.pointee.writers[name] = writer
                }
            }
        }
        return result
    }

    var value: Bucket { Self.decode(handle) }
}
