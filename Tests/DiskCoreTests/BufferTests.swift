import XCTest
@testable import DiskCore
@testable import DiskMonitor

final class BufferTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    override func tearDownWithError() throws {
        if FileManager.default.fileExists(atPath: root.path) { try FileManager.default.removeItem(at: root) }
    }
    private var sample: Bucket {
        var b = Bucket()
        b.samples = 1
        b.seconds = 1
        b.disk = 50
        b.writers["Example"] = Writer(bytes: 35, peak: 35, active: 1)
        return b
    }

    func testLimitCoversBothQueuesAndPreservesLiveChart() throws {
        let h = History(storage: .memory, archive: Archive(directory: root), now: 0)
        h.add(sample, now: 1)
        let bytes = h.bufferBytes
        XCTAssertGreaterThan(bytes, 0)
        h.setLimit(bytes: bytes * 2, now: 1)
        h.add(sample, now: 2)
        XCTAssertEqual(h.bufferBytes, bytes)
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        try h.change(to: .balanced, now: 3)
        h.add(sample, now: 4)
        XCTAssertEqual(h.bufferBytes, 0)
        XCTAssertEqual(h.recent(now: 5).count, 3)
        XCTAssertEqual(h.day(0..<300, now: 5)[0]?.disk, 150)
        XCTAssertFalse(try h.flush(now: 5, includeMemory: true))
        XCTAssertEqual(try HistoryFile.list(in: root).count, 1)
    }

    func testFailureRetainsDataUntilDelayedRetry() throws {
        let h = History(storage: .memory, archive: Archive(directory: root, createIfMissing: false), now: 0)
        h.add(sample, now: 1)
        h.setLimit(bytes: 1, now: 1)
        XCTAssertNotNil(h.warning)
        XCTAssertGreaterThan(h.bufferBytes, 0)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        h.add(sample, now: 299)
        XCTAssertTrue(try HistoryFile.list(in: root).isEmpty)
        h.add(sample, now: 301)
        XCTAssertEqual(h.bufferBytes, 0)
        XCTAssertNil(h.warning)
        let file = try XCTUnwrap(HistoryFile.list(in: root).first)
        XCTAssertEqual(try HistorySnapshot(file: file.url).total.disk, 150)
    }

    func testLimitIsOptInAndPersistent() throws {
        let id = UUID().uuidString
        let prefs = try XCTUnwrap(UserDefaults(suiteName: id))
        defer { prefs.removePersistentDomain(forName: id) }
        let model = Model(directory: root, defaults: prefs)
        XCTAssertEqual(model.limitMB, 0)
        model.limitMB = 17
        XCTAssertEqual(Model(directory: root, defaults: prefs).limitMB, 17)
        model.limitMB = 0
        XCTAssertEqual(Model(directory: root, defaults: prefs).limitMB, 0)
    }
}
