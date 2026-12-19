import XCTest
import CDisk
@testable import DiskCore

final class RustCoreTests: XCTestCase {
    func testBridgeUsesStartTimeAndRetainsCurrentSnapshot() throws {
        let sampler = Sampler()
        let own = Identity(pid: getpid(), start: 1)
        let other = Identity(pid: 999999, start: 3)
        let first = Snapshot(time: Date(timeIntervalSince1970: 1), listed: 2,
            processes: [own: 100, other: 10], diskID: 2, bytes: 20)
        let next = Snapshot(time: Date(timeIntervalSince1970: 6), listed: 2,
            processes: [own: 175, other: 35], diskID: 2, bytes: 80)
        let value = try XCTUnwrap(sampler.delta(from: first, to: next, detail: .standard))
        XCTAssertEqual(next.processes[own], 175)
        XCTAssertEqual(value.disk, 60)
        XCTAssertEqual(value.monitor, 75)
        XCTAssertEqual(value.writers["DiskWhisper"]?.peak, 15)
        XCTAssertEqual(value.writers["DiskWhisper"]?.peakTime, next.time)
        XCTAssertEqual(value.writers.values.reduce(0) { $0 + $1.bytes }, 100)
    }

    func testNativeUnicodeGroupingAndPeakTimes() throws {
        let d = DWDevice()
        let bucket = RustBucket(owned: try XCTUnwrap(dw_difference(nil, 0, nil, 0, d, d, 2, true, 0)))
        dw_record(bucket.handle, "編輯器", "編輯器", 10, 1)
        dw_record(bucket.handle, "輔助程序", "編輯器", 40, 1)
        let later = RustBucket(owned: try XCTUnwrap(dw_difference(nil, 0, nil, 0, d, d, 1, true, 0)))
        dw_record(later.handle, "編輯器", "編輯器", 20, 2)
        dw_bucket_merge(bucket.handle, later.handle)
        let b = bucket.value
        XCTAssertEqual(b.writers.count, 2)
        XCTAssertEqual(b.grouped.writers["編輯器"]?.bytes, 70)
        XCTAssertEqual(b.grouped.writers["編輯器"]?.active, 3)
        XCTAssertEqual(b.grouped.writers["編輯器"]?.peak, 25)
        XCTAssertEqual(b.grouped.writers["編輯器"]?.peakTime, Date(timeIntervalSinceReferenceDate: 1))
        XCTAssertNil(b.disk)
        XCTAssertEqual(b.detailed, 2)
    }
}
