import XCTest
@testable import DiskCore
@testable import DiskMonitor

final class LocationTests: XCTestCase {
    private let id = UUID().uuidString
    private var root: URL { FileManager.default.temporaryDirectory.appendingPathComponent(id) }
    private var custom: URL { root.appendingPathComponent("自訂 歷史") }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: custom, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        UserDefaults(suiteName: id)?.removePersistentDomain(forName: id)
        try FileManager.default.removeItem(at: root)
    }

    @MainActor func testLocationPersistsAndSaveOnceDoesNotEnableAutoSave() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: id))
        let model = Model(directory: root, defaults: defaults)
        model.configure(detail: .detailed, storage: .memory)
        model.saveMemoryOnExit = false
        RunLoop.main.run(until: Date().addingTimeInterval(1.2))
        try model.setHistoryDirectory(custom)
        XCTAssertTrue(try HistoryFile.list(in: custom).isEmpty)
        XCTAssertThrowsError(try model.setHistoryDirectory(root.appendingPathComponent("missing")))
        XCTAssertEqual(model.historyDirectory.path, custom.path)
        XCTAssertFalse(try model.finish { .cancel })
        XCTAssertTrue(try HistoryFile.list(in: custom).isEmpty)
        XCTAssertTrue(try model.finish { .save })
        XCTAssertFalse(model.saveMemoryOnExit)
        XCTAssertTrue(try HistoryFile.list(in: root).isEmpty)
        let file = try XCTUnwrap(HistoryFile.list(in: custom).first)
        XCTAssertFalse(try SavedHistory(contentsOf: file.url).timeline.isEmpty)
        let reopened = Model(directory: root, defaults: defaults)
        XCTAssertEqual(reopened.historyDirectory.path, custom.path)
        XCTAssertFalse(reopened.saveMemoryOnExit)
        try reopened.setHistoryDirectory(nil)
        XCTAssertEqual(reopened.historyDirectory.path, root.path)
        XCTAssertNil(defaults.string(forKey: "historyDirectory"))
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.url.path))
    }

    func testSwitchInvalidatesCachedDayAndKeepsUnwrittenDataThroughDisconnect() throws {
        let now = Int(Date().timeIntervalSince1970) / 300 * 300
        let range = now..<(now + 300)
        var bucket = Bucket()
        bucket.disk = 1200
        bucket.seconds = 5
        bucket.samples = 1
        let original = Archive(directory: root)
        try original.save([now: bucket])
        for mode in Storage.allCases {
            let history = History(storage: mode, archive: original, now: now)
            history.add(bucket, now: now)
            XCTAssertEqual(history.day(range, now: now)[now]?.disk, 2400)
            let location = custom.appendingPathComponent(mode.rawValue)
            history.switchArchive(to: Archive(directory: location, createIfMissing: false))
            XCTAssertEqual(history.day(range, now: now)[now]?.disk, 1200)
            XCTAssertThrowsError(try history.flush(now: now, includeMemory: true))
            XCTAssertFalse(FileManager.default.fileExists(atPath: location.path))
            try FileManager.default.createDirectory(at: location, withIntermediateDirectories: true)
            XCTAssertTrue(try history.flush(now: now, includeMemory: true))
            XCTAssertFalse(try history.flush(now: now, includeMemory: true))
            XCTAssertEqual(history.day(range, now: now)[now]?.disk, 1200)
        }
        XCTAssertEqual(try HistoryFile.list(in: root).count, 1)
    }
}
