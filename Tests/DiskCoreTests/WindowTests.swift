import XCTest
@testable import DiskCore
@testable import DiskMonitor

final class WindowTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private let now = 1_800_000_000
    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
    }

    private func sample(_ value: UInt64) -> Bucket {
        var b = Bucket()
        b.disk = value
        b.monitor = 2
        b.samples = 1
        b.seconds = 5
        b.writers["Demo"] = Writer(bytes: value, peak: Double(value), active: 5)
        return b
    }

    func testCustomUnitsAndBounds() {
        XCTAssertEqual(WindowPicker.minutes("31", .minute), 31)
        XCTAssertEqual(WindowPicker.minutes("2", .hour), 120)
        XCTAssertEqual(WindowPicker.minutes("90", .day), 129600)
        XCTAssertEqual(WindowPicker.minutes("1", .week), 10080)
        for value in ["0", "-3", "13", "x", String(Int.max)] { XCTAssertNil(WindowPicker.minutes(value, .week)) }
        XCTAssertEqual(RecentWindow(minutes: 0).minutes, 15)
        for m in [1, 5, 15, 16, 30, 60, 127, 1440, 10080, 129600] {
            let window = RecentWindow(minutes: m)
            let start = window.bin(window.lowerBound(at: now))
            XCTAssertLessThanOrEqual((now - start) / window.step + 1, 49)
        }
    }

    func testTrailingRangeUsesOneCopyAcrossFlushAndDoesNotLoadOldFolder() throws {
        let archive = Archive(directory: root)
        let history = History(storage: .memory, archive: archive, now: now)
        let window = RecentWindow(minutes: 30)
        try archive.save([now - 2100: sample(999), now - 1500: sample(30), now - 300: sample(11)])
        history.add(sample(9), now: now - 45)
        history.add(sample(3), now: now - 2)
        let key = WindowCacheKey(window, at: now, revision: history.revision)
        let (saved, warning) = key.load(archive, at: now)
        XCTAssertNil(warning)
        let a = history.rolling(window, now: now, saved: saved)
        XCTAssertEqual(a[now - 300]?.disk, 23)
        XCTAssertEqual(a[now - 300]?.writers["Demo"]?.bytes, 23)
        XCTAssertEqual(a.count, 2)
        XCTAssertEqual(history.rolling(RecentWindow(minutes: 1), now: now, saved: saved).count, 2)
        XCTAssertEqual(history.rolling(RecentWindow(minutes: 1), now: now + 20, saved: saved).count, 1)
        XCTAssertTrue(try history.flush(now: now, includeMemory: true))
        let after = WindowCacheKey(window, at: now, revision: history.revision)
        XCTAssertNotEqual(key, after)
        let b = history.rolling(window, now: now, saved: after.load(archive, at: now).0)
        XCTAssertEqual(b[now - 300]?.disk, 23)
        history.switchArchive(to: Archive(directory: root.appendingPathComponent("new")))
        XCTAssertNotEqual(after, WindowCacheKey(window, at: now, revision: history.revision))
        XCTAssertTrue(history.rolling(window, now: now, saved: [:]).isEmpty)
    }

    func testWeekSlidesWithinCachedFirstColumn() throws {
        let window = RecentWindow(minutes: 10080)
        let archive = Archive(directory: root)
        let start = window.lowerBound(at: now)
        try archive.save([start: sample(22), start + 300: sample(11), now - 600: sample(15)])
        let key = WindowCacheKey(window, at: now, revision: 0)
        let (saved, _) = key.load(archive, at: now)
        let h = History(storage: .memory, archive: archive, now: now)
        XCTAssertEqual(key, WindowCacheKey(window, at: now + 60, revision: 0))
        XCTAssertEqual(h.rolling(window, now: now, saved: saved).values.compactMap(\.disk).reduce(0,+), 48)
        XCTAssertEqual(h.rolling(window, now: now + 60, saved: saved).values.compactMap(\.disk).reduce(0,+), 26)
    }

    @MainActor func testOneDayIsSharedAndPersists() throws {
        let id = UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: id))
        defer { prefs.removePersistentDomain(forName: id) }
        let key = Int(Date().timeIntervalSince1970) / 300 * 300 - 3600
        try Archive(directory: root).save([key: sample(678)])
        let model = Model(directory: root, defaults: prefs)
        model.visible = true
        var summary: Report?
        model.observeSummary { summary = $0 }
        defer { model.observeSummary(nil); model.visible = false }
        model.window = RecentWindow(minutes: 1440)
        let end = Date().addingTimeInterval(3)
        while (summary?.window != model.window || summary?.loading != false || model.report?.loading != false)
            && Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        XCTAssertEqual(PlotData(summary, day: nil).total.disk, 678)
        XCTAssertEqual(PlotData(model.report, day: nil).total.disk, 678)
        XCTAssertEqual(Model(directory: root, defaults: prefs).window, model.window)
        XCTAssertEqual(try HistoryFile.list(in: root).count, 1)
    }
}
