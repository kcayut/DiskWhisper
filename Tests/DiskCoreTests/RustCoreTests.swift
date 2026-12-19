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

extension RustCoreTests {
    func testRAMToArchiveRoundTripAndNoPeriodicWrite() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = Archive(directory: root)
        let history = History(storage: .memory, archive: archive, now: 0)
        let d = DWDevice(id: 1, bytes: 0, known: true)
        let b = RustBucket(owned: try XCTUnwrap(dw_difference(nil, 0, nil, 0, d, d, 1, true, 0)))
        dw_record(b.handle, "分頁", "瀏覽器", 100, 1)
        for tick in 1...3600 { history.add(b, now: tick) }
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        XCTAssertFalse(history.hasPending)
        XCTAssertEqual(history.unsavedKeys(now: 3600).count, 13)
        XCTAssertEqual(history.recent(now: 3600).count, 900)
        XCTAssertTrue(try history.flush(now: 3600, includeMemory: true))
        XCTAssertFalse(try history.flush(now: 3601, includeMemory: true))
        let file = try XCTUnwrap(HistoryFile.list(in: root).first)
        let stats = try HistorySnapshot(file: file.url).total
        XCTAssertEqual(stats.disk, 0)
        XCTAssertEqual(stats.samples, 3600)
        XCTAssertEqual(stats.writers["分頁"]?.bytes, 360000)
        XCTAssertEqual(stats.grouped.writers["瀏覽器"]?.active, 3600)
    }

    func testImportedWriterNamesAndGroupsSurviveUTF8Bridge() {
        var b = Bucket()
        b.seconds = 1
        b.samples = 1
        b.writers["編輯\u{0}器"] = Writer(bytes: 10, peak: 10, active: 1)
        b.applications = ["😀": Writer(bytes: 10, peak: 10, active: 1)]
        let decoded = RustBucket(b).value
        XCTAssertEqual(decoded.writers["編輯\u{0}器"]?.bytes, 10)
        XCTAssertEqual(decoded.grouped.writers["😀"]?.active, 1)
    }
}

extension RustCoreTests {
    func testRC1AndRustCodecInteroperateInBothDirections() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var b = Bucket()
        b.seconds = 5
        b.samples = 1
        b.disk = 50
        b.writers["舊版"] = Writer(bytes: 40, peak: 8, active: 5)
        try Archive(directory: root).save([300: b])
        let file = try XCTUnwrap(HistoryFile.list(in: root).first)
        let legacyData = try (Data(contentsOf: file.url) as NSData).decompressed(using: .lzfse)
        let old = try PropertyListDecoder().decode(Timeline.self, from: legacyData as Data)
        XCTAssertEqual(old[300]?.writers["舊版"]?.bytes, 40)
        let rc1 = try legacyData.compressed(using: .lzfse)
        let url = root.appendingPathComponent("rc1.dwm")
        try (rc1 as Data).write(to: url)
        XCTAssertEqual(try SavedHistory(contentsOf: url).timeline[300]?.disk, 50)
    }

    func testRustHistoricalReportMatchesSwiftForMixedArchives() {
        var legacy = Bucket()
        legacy.samples = 1
        legacy.seconds = 1
        legacy.disk = 17
        legacy.writers["主程式"] = Writer(bytes: 10, peak: 10, active: 1)
        var current = legacy
        current.writers["Helper"] = Writer(bytes: 30, peak: 30, active: 1)
        current.applications = ["主程式": Writer(bytes: 40, peak: 40, active: 1)]
        var reference = Bucket()
        let full = RustReport()
        for i in 0..<120 {
            let batch = RustReport()
            for tick in 0..<5 {
                let v = (i + tick) % 3 == 0 ? legacy : current
                reference.merge(v)
                batch.add(v, at: i % 7)
            }
            XCTAssertTrue(full.append(batch))
        }
        let result = full.total
        XCTAssertEqual(result.samples, reference.samples)
        XCTAssertEqual(full.values.count, 7)
        XCTAssertEqual(result.disk, reference.disk)
        XCTAssertEqual(result.grouped.writers["主程式"]?.active, reference.grouped.writers["主程式"]?.active)
        XCTAssertEqual(result.grouped.writers["主程式"]?.bytes, reference.grouped.writers["主程式"]?.bytes)
        XCTAssertEqual(result.grouped.writers["主程式"]?.peak, reference.grouped.writers["主程式"]?.peak)
    }
}
