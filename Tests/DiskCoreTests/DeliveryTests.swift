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

extension DeliveryTests {
    func testDeviceChangeNeverCrossesReconnectionOrReset() throws {
        let old = DriveReading(number: 5, id: 90, count: 20)
        XCTAssertNil(old.change(since: nil))
        XCTAssertNil(DriveReading(number: 5, id: 91, count: 25).change(since: old))
        XCTAssertNil(DriveReading(number: 5, id: 90, count: 2).change(since: old))
        XCTAssertEqual(DriveReading(number: 5, id: 90, count: 25).change(since: old), 5)
        let readings = DriveReading.read()
        print("Readable drives", readings.map(\.number))
        XCTAssertTrue(readings.contains { $0.number == 0 })
    }

    func testSMARTMissingDataIsNotAHealthyReading() throws {
        XCTAssertThrowsError(try SSDHealth(data: Data("{}".utf8)))
        let json = #"{"smart_status":{"passed":false},"nvme_smart_health_information_log":{"percentage_used":102}}"#
        let health = try SSDHealth(data: Data(json.utf8))
        XCTAssertEqual(health.passed, false)
        XCTAssertEqual(health.used, 102)
        XCTAssertNil(health.temperature)
        if ProcessInfo.processInfo.environment["DISKWHISPER_TEST_SMART"] == "1" {
            let live = try SSDHealth.read()
            XCTAssertNotNil(live.passed)
            print("SMART live read successful")
        }
    }

    @MainActor func testWeeklyReportUsesOnlyRecordedDays() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        var value = Bucket()
        value.disk = 300
        value.samples = 1
        value.seconds = 5
        let now = Date()
        try Archive(directory: root).save([Int(now.timeIntervalSince1970) / 300 * 300: value])
        let start = try XCTUnwrap(Calendar.current.date(byAdding: .day, value: -6, to: now))
        let snapshot = try HistorySnapshot(directory: root, from: start, through: now)
        let text = WeeklyReport.text(for: snapshot)
        XCTAssertTrue(text.contains("1 / 7"))
        XCTAssertTrue(text.contains("日均 300 B"))
        XCTAssertEqual(text.components(separatedBy: "—    監控").count - 1, 6)
    }
}

extension DeliveryTests {
    func testOnDemandLookupOnlyIncludesWritableOpenFiles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let a = directory.appendingPathComponent("寫入測試")
        let b = directory.appendingPathComponent("讀取測試")
        try Data().write(to: a)
        try Data().write(to: b)
        let output = try FileHandle(forWritingTo: a)
        let input = try FileHandle(forReadingFrom: b)
        defer { try? output.close(); try? input.close() }
        let target = try XCTUnwrap(Sampler().read().processes.keys.first { $0.pid == getpid() })
        let first = FileActivity.snapshot([target])
        let key = try XCTUnwrap(first.keys.first { $0.hasSuffix("/寫入測試") })
        XCTAssertFalse(first.keys.contains { $0.hasSuffix("/讀取測試") })
        try output.write(contentsOf: Data([1, 2, 3]))
        XCTAssertNotEqual(first[key], FileActivity.snapshot([target])[key])
        XCTAssertTrue(FileActivity.snapshot([Identity(pid: getpid(), start: 0)]).isEmpty)
    }
}

import SwiftUI
extension DeliveryTests {
    @MainActor func testOptInSummaryAndDeviceLayout() throws {
        _ = NSApplication.shared
        let id = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        defer { defaults.removePersistentDomain(forName: id) }
        let model = Model(directory: root, defaults: defaults)
        XCTAssertEqual(SummaryView.size(for: model), SummaryView.size)
        model.budgetGB = 1000
        model.rateMB = 500
        let summary = NSHostingView(rootView: SummaryView(model: model, summary: SummaryModel(), showDetails: {}))
        XCTAssertEqual(summary.fittingSize, SummaryView.size(for: model))
        let drive = NSHostingView(rootView: DrivesView())
        XCTAssertEqual(drive.fittingSize.width, 460)
        XCTAssertLessThan(drive.fittingSize.height, 500)
        let inspect = NSHostingView(rootView: FileActivityView(process: "Example"))
        XCTAssertEqual(inspect.fittingSize.width, 550)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        XCTAssertEqual(defaults.integer(forKey: "rateMB"), 500)
    }
}
