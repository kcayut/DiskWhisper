import XCTest
@testable import DiskCore
@testable import DiskMonitor

final class DeliveryTests: XCTestCase {
    func testCSVPreservesSelectionAndNeutralizesFormulaNames() {
        var b = Bucket()
        b.seconds = 10
        for name in ["normal", "\t=APP(\"a,b\")", "@x", "hide"] {
            b.writers[name] = Writer(bytes: name == "normal" ? 999 : 10, peak: 1.5,
                                     peakTime: Date(timeIntervalSince1970: 0), active: 4)
        }
        var filters = ProcessFilters()
        filters.excluded = "hide"
        let text = String(decoding: RankingCSV.encode(filters.rows(in: b, order: ProcessOrder()), seconds: 10), as: UTF8.self)
        XCTAssertTrue(text.hasPrefix("\u{feff}"))
        XCTAssertTrue(text.contains("\r\n\"normal\",999,1.5,1970-01-01T00:00:00Z,4.0,10.0,40.0\r\n"))
        XCTAssertTrue(text.contains("\"' =APP(\"\"a,b\"\")\""))
        XCTAssertTrue(text.contains("\"'@x\""))
        XCTAssertFalse(text.contains("hide"))
    }

    func testDayIgnoresRenamedBackupsAndRejectsInvalidData() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = Archive(directory: root)
        var sample = Bucket()
        sample.disk = 10
        try archive.save([300: sample])
        let backup = root.appendingPathComponent("300-300-copy-\(UUID()).dwm")
        let original = try XCTUnwrap(HistoryFile.list(in: root).first)
        try FileManager.default.copyItem(at: original.url, to: backup)
        sample.disk = UInt64.max
        try archive.save([300: sample])
        sample.seconds = -1
        try archive.save([600: sample])
        let (day, failures) = try archive.load(range: 0..<900)
        XCTAssertEqual(failures, 2)
        XCTAssertEqual(day[300]?.disk, 10)
        try archive.prune(now: Archive.retention + 901)
        XCTAssertTrue(FileManager.default.fileExists(atPath: backup.path))
    }
}

extension DeliveryTests {
    func testWatchResetsOnDayChangeAndSleep() {
        var clock = Calendar(identifier: .gregorian)
        clock.timeZone = TimeZone(secondsFromGMT: 0)!
        var watch = WriteWatch(budgetGB: 1, rateMB: 10)
        var sample = Bucket()
        sample.disk = 50_000_000
        sample.seconds = 5
        var loads = 0
        for i in 1...6 {
            watch.update(at: Date(timeIntervalSince1970: Double(i * 5)), sample: sample, calendar: clock) { _ in
                loads += 1
                return (750_000_000, false)
            }
            XCTAssertEqual(watch.status.sustained, i == 6)
            XCTAssertEqual(watch.status.overBudget, i == 6)
        }
        XCTAssertEqual(loads, 1)
        XCTAssertEqual(watch.status.today, 1_000_000_000)
        watch.update(at: Date(timeIntervalSince1970: 1000), sample: nil, calendar: clock) { _ in
            XCTFail(); return (nil, false)
        }
        XCTAssertFalse(watch.status.sustained)
        XCTAssertTrue(watch.status.overBudget)
        watch.update(at: Date(timeIntervalSince1970: 86400), sample: sample, calendar: clock) { range in
            XCTAssertEqual(range.lowerBound, 86400)
            return (50_000_000, true)
        }
        XCTAssertFalse(watch.status.warning)
        XCTAssertTrue(watch.status.incomplete)
        XCTAssertEqual(watch.status.today, sample.disk)
    }

    func testDisabledWatchNeverLoadsHistory() {
        var watch = WriteWatch(budgetGB: 0, rateMB: 0)
        watch.update(at: Date(), sample: nil) { _ in XCTFail(); return (nil, false) }
        XCTAssertEqual(watch.status, WriteStatus())
    }

    func testAppGroupingAndLegacyArchive() throws {
        XCTAssertEqual(Sampler.application("/Applications/Editor.app/Contents/Helper.app/Contents/MacOS/Agent",
                                            fallback: "Agent"), "Editor")
        XCTAssertEqual(Sampler.application("/usr/bin/cp", fallback: "cp"), "cp")
        var old = Bucket()
        old.seconds = 5
        old.writers["Editor"] = Writer(bytes: 12, peak: 3, active: 4)
        var new = Bucket()
        new.seconds = 5
        new.writers["Editor"] = Writer(bytes: 20, peak: 4, active: 5)
        new.writers["Agent"] = Writer(bytes: 30, peak: 6, active: 5)
        new.applications = ["Editor": Writer(bytes: 50, peak: 10, active: 5)]
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let archive = Archive(directory: root)
        try archive.save([300: old, 600: new])
        let data = try HistorySnapshot(file: XCTUnwrap(HistoryFile.list(in: root).first).url)
        XCTAssertEqual(data.total.writers.count, 2)
        XCTAssertEqual(data.total.grouped.writers.count, 1)
        XCTAssertEqual(data.total.grouped.writers["Editor"]?.bytes, 62)
        XCTAssertEqual(data.total.grouped.writers["Editor"]?.active, 9)
        XCTAssertEqual(data.total.grouped.writers["Editor"]?.peak, 10)
        new.merge(old)
        XCTAssertEqual(new.grouped.writers["Editor"]?.bytes, 62)
    }
}
