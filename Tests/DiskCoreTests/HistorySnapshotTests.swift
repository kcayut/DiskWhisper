import XCTest
import SwiftUI
@testable import DiskCore
@testable import DiskMonitor

final class HistorySnapshotTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let base = 1_728_000_000
    private let day = 86400
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }
    private func date(_ offset: Int) -> Date { Date(timeIntervalSince1970: Double(base + day * offset)) }
    private func bucket(_ bytes: UInt64?, peak: Double = 10) -> Bucket {
        var item = Bucket()
        item.samples = 5
        item.seconds = 25
        item.disk = bytes
        item.monitor = 5
        item.writers["Test"] = Writer(bytes: 60, peak: peak, peakTime: date(0), active: 15)
        return item
    }

    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
    }

    func testSingleArchiveIsReadOnlyAndRenamedCopyIsNotCountedTwice() throws {
        let archive = Archive(directory: root)
        try archive.save([base: bucket(100), base + 600: bucket(200)])
        let original = try XCTUnwrap(HistoryFile.list(in: root).first)
        let copy = root.appendingPathComponent("備份.dwm")
        try FileManager.default.copyItem(at: original.url, to: copy)
        let data = try Data(contentsOf: copy)
        let loaded = try HistorySnapshot(file: copy)
        XCTAssertEqual(loaded.dates.count, 3)
        XCTAssertNil(loaded.values[base + 300])
        XCTAssertEqual(loaded.total.disk, 300)
        XCTAssertEqual(loaded.total.samples, 10)
        XCTAssertEqual(try Data(contentsOf: copy), data)
        let report = try HistorySnapshot(directory: root, from: date(0), through: date(0), calendar: utc)
        XCTAssertEqual(report.total.disk, 300)
        XCTAssertEqual(report.fileCount, 1)
    }

    func testDailyTotalsAveragePeakMissingDaysAndZero() throws {
        let archive = Archive(directory: root)
        try archive.save([base - 300: bucket(999), base: bucket(200)])
        try archive.save([base: bucket(400, peak: 500), base + day: bucket(nil)])
        try archive.save([base + 3 * day: bucket(0), base + 4 * day: bucket(200), base + 5 * day: bucket(999)])
        let report = try HistorySnapshot(directory: root, from: date(0), through: date(4), calendar: utc)
        XCTAssertEqual(report.dates.count, 5)
        XCTAssertEqual(report.recordedDays, 3)
        XCTAssertEqual(report.dailyAverage, 266)
        XCTAssertEqual(report.busiestDay, base)
        XCTAssertEqual(report.values[base]?.disk, 600)
        XCTAssertNil(report.values[base + 2 * day])
        XCTAssertEqual(report.total.disk, 800)
        XCTAssertEqual(report.total.monitor, 25)
        XCTAssertEqual(report.total.writers["Test"]?.bytes, 300)
        XCTAssertEqual(report.total.writers["Test"]?.peak, 500)
        XCTAssertEqual(report.total.writers["Test"]?.active, 75)
        XCTAssertEqual(report.total.seconds, 125)
        XCTAssertEqual(report.total.samples, 25)
    }

    func testEmptyInvalidAndDamagedFiles() throws {
        XCTAssertThrowsError(try HistorySnapshot(directory: root, from: date(0), through: date(0), calendar: utc))
        XCTAssertThrowsError(try HistorySnapshot(directory: root, from: date(0), through: date(90), calendar: utc))
        XCTAssertThrowsError(try HistorySnapshot(directory: root, from: date(2), through: date(1), calendar: utc))
        try Archive(directory: root).save([base: bucket(55)])
        let broken = root.appendingPathComponent("\(base)-\(base)-\(UUID()).dwm")
        try Data([4,5,6,7]).write(to: broken)
        XCTAssertThrowsError(try HistorySnapshot(file: broken))
        let report = try HistorySnapshot(directory: root, from: date(0), through: date(0), calendar: utc)
        XCTAssertEqual(report.failed, 1)
        XCTAssertEqual(report.total.disk, 55)
    }

    @MainActor func testHistoryViewAndReturnToLive() throws {
        _ = NSApplication.shared
        let archive = Archive(directory: root)
        try archive.save([base: bucket(500), base + day: bucket(1400), base + day * 3: bucket(50)])
        let model = Model(directory: root)
        model.visible = true
        let report = try HistorySnapshot(directory: root, from: date(-3), through: date(3), calendar: utc)
        model.display(report)
        let view = NSHostingView(rootView: Dashboard(model: model))
        view.frame = NSRect(x: 0, y: 0, width: 850, height: 670)
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        view.layoutSubtreeIfNeeded()
        XCTAssertNil(model.report)
        XCTAssertEqual(PlotData(nil, day: nil, snapshot: model.snapshot).slots.count, 7)
        XCTAssertEqual(model.snapshot?.total.disk, 1950)
        XCTAssertLessThanOrEqual(view.fittingSize.width, 850)
        if let output = ProcessInfo.processInfo.environment["DISK_MONITOR_PREVIEW"] {
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let url = URL(fileURLWithPath: output).deletingLastPathComponent().appendingPathComponent("history.png")
            try image.representation(using: .png, properties: [:])?.write(to: url)
        }
        model.day = nil
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        XCTAssertNil(model.snapshot)
        XCTAssertNotNil(model.report)
        model.visible = false
        XCTAssertEqual(try HistoryFile.list(in: root).count, 1)
    }

    func testExistingArchiveIfProvided() throws {
        guard let path = ProcessInfo.processInfo.environment["DISK_MONITOR_TEST_ARCHIVE"] else { throw XCTSkip("未指定舊版存檔") }
        let url = URL(fileURLWithPath: path)
        let loaded = try HistorySnapshot(file: url)
        print("actual archive: \(loaded.total.samples) samples, \(loaded.values.count) intervals")
        XCTAssertGreaterThan(loaded.total.samples, 0)
        let day = try XCTUnwrap(loaded.dates.first)
        let date = Date(timeIntervalSince1970: Double(day))
        let stats = try HistorySnapshot(directory: url.deletingLastPathComponent(), from: date, through: date)
        XCTAssertGreaterThan(stats.fileCount, 0)
        XCTAssertEqual(stats.failed, 0)
        print("actual archive daily stats: \(stats.fileCount) files, \(stats.total.samples) samples")
    }
}

extension HistorySnapshotTests {
    func testNinetyDaysAndLocalMidnight() throws {
        let archive = Archive(directory: root)
        var taipei = utc
        taipei.timeZone = try XCTUnwrap(TimeZone(identifier: "Asia/Taipei"))
        let midnight = base + 16 * 3600
        try archive.save([midnight - 300: bucket(400), midnight: bucket(550)])
        try archive.save([base + 89 * day: bucket(250)])
        let report = try HistorySnapshot(directory: root, from: date(0), through: date(89), calendar: taipei)
        XCTAssertEqual(report.dates.count, 90)
        XCTAssertEqual(report.values[midnight]?.disk, 550)
        XCTAssertEqual(report.recordedDays, 3)
        XCTAssertEqual(report.total.disk, 1200)
        XCTAssertEqual(report.dailyAverage, 400)
        XCTAssertEqual(report.busiestDay, midnight)
    }

    @MainActor func testPickerAndSingleFileLayout() throws {
        _ = NSApplication.shared
        try Archive(directory: root).save([base: bucket(150), base + 3 * day: bucket(300)])
        let model = Model(directory: root)
        let url = try XCTUnwrap(HistoryFile.list(in: root).first?.url)
        let snapshot = try HistorySnapshot(file: url)
        XCTAssertEqual(snapshot.total.disk, 450)
        XCTAssertLessThanOrEqual(snapshot.dates.count, 48)
        for mode in [HistoryMode.file, .statistics] {
            let picker = NSHostingView(rootView: HistoryPicker(model: model, mode: mode)
                .background(Color(nsColor: .windowBackgroundColor)))
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 492, height: 400),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = picker
            RunLoop.main.run(until: Date().addingTimeInterval(0.25))
            picker.frame = NSRect(origin: .zero, size: picker.fittingSize)
            picker.layoutSubtreeIfNeeded()
            XCTAssertEqual(picker.fittingSize.width, 492)
            XCTAssertLessThanOrEqual(picker.fittingSize.height, 520)
            if let output = ProcessInfo.processInfo.environment["DISK_MONITOR_PREVIEW"] {
                let image = try XCTUnwrap(picker.bitmapImageRepForCachingDisplay(in: picker.bounds))
                picker.cacheDisplay(in: picker.bounds, to: image)
                let file = URL(fileURLWithPath: output).deletingLastPathComponent()
                    .appendingPathComponent(mode == .file ? "chooser.png" : "period.png")
                try image.representation(using: .png, properties: [:])?.write(to: file)
            }
            window.close()
        }
    }
}
