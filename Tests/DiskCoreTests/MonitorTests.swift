import XCTest
@testable import DiskCore

final class MonitorTests: XCTestCase {
    func testHostCounters() throws {
        let sampler = Sampler()
        let start = sampler.read()
        XCTAssertGreaterThan(start.processes.count, 0)
        XCTAssertNotNil(start.diskID)
        print("disk0", start.bytes, "readable", start.processes.count, "/", start.listed)
        XCTAssertTrue(start.processes.keys.contains { $0.pid == getpid() })
    }
}

extension MonitorTests {
    private func withArchive(_ body: (Archive) throws -> Void) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try body(Archive(directory: root))
    }
    private func reading(_ bytes: UInt64, _ time: Int, pidStart: UInt64 = 1) -> Snapshot {
        Snapshot(time: Date(timeIntervalSince1970: Double(time)), listed: 1,
                 processes: [Identity(pid: getpid(), start: pidStart): bytes], diskID: 123, bytes: bytes)
    }

    func testAllSamplingAndStorageCombinations() throws {
        for detail in Detail.allCases {
            for mode in Storage.allCases {
                try withArchive { archive in
                    let history = History(storage: mode, archive: archive, now: 0)
                    let sample = try XCTUnwrap(Sampler().delta(from: reading(20, 0),
                        to: reading(120, Int(detail.interval)), detail: detail))
                    XCTAssertEqual(sample.monitor, 100)
                    XCTAssertEqual(sample.writers.values.first?.peak, 100 / detail.interval)
                    XCTAssertEqual(sample.detailed, detail == .detailed ? 1 : 0)
                    history.add(sample, now: 300)
                    XCTAssertFalse(FileManager.default.fileExists(atPath: archive.directory.path))
                    history.add(sample, now: 1800)
                    try history.flush(now: 1800)
                    let fresh = History(storage: mode, archive: archive, now: 1801)
                    let data = fresh.day(0..<3600, now: 1801)
                    XCTAssertEqual(data.count, mode == .balanced ? 2 : 0)
                    XCTAssertEqual(data[300]?.disk, mode == .balanced ? 100 : nil)
                    XCTAssertEqual(history.day(0..<3600, now: 1801).count, 2)
                    if mode != .balanced {
                        XCTAssertFalse(FileManager.default.fileExists(atPath: archive.directory.path))
                    }
                }
            }
        }
    }

    func testPrivacyAndSameBucketMerging() throws {
        try withArchive { archive in
            let history = History(storage: .memory, archive: archive, now: 0)
            var value = Bucket()
            value.disk = 32
            history.add(value, now: 5)
            try history.change(to: .balanced, now: 6)
            value.disk = 2
            history.add(value, now: 7)
            try history.change(to: .memory, now: 8)
            history.add(value, now: 9)
            try history.change(to: .balanced, now: 10)
            history.add(value, now: 11)
            try history.flush(now: 12)
            XCTAssertEqual(history.day(0..<3600, now: 12)[0]?.disk, 38)
            XCTAssertEqual(try archive.load(range: 0..<3600).0[0]?.disk, 4)
            XCTAssertEqual(history.recent(now: 1000).count, 0)
            XCTAssertEqual(history.day(0..<3600, now: 90000)[0]?.disk, 4)
            try archive.prune(now: Archive.retention + 301)
            XCTAssertTrue(try archive.load(range: 0..<3600).0.isEmpty)
        }
    }

    func testResetReuseAndSleep() {
        let sampler = Sampler()
        let first = reading(150, 0)
        let reused = sampler.delta(from: first, to: reading(200, 1, pidStart: 2), detail: .detailed)
        XCTAssertEqual(reused?.writers.count, 0)
        XCTAssertEqual(reused?.disk, 50)
        let reset = sampler.delta(from: first, to: reading(100, 5), detail: .standard)
        XCTAssertNil(reset?.disk)
        XCTAssertEqual(reset?.writers.count, 0)
        XCTAssertNil(sampler.delta(from: first, to: reading(300, 3600), detail: .standard))
    }

    func testWriteFailureKeepsPending() throws {
        try withArchive { archive in
            try Data().write(to: archive.directory)
            let history = History(storage: .balanced, archive: archive, now: 0)
            history.add(Bucket(), now: 1800)
            XCTAssertNotNil(history.warning)
            XCTAssertTrue(history.hasPending)
            XCTAssertEqual(history.unsavedKeys(now: 1800).count, 1)
            XCTAssertThrowsError(try history.change(to: .memory, now: 1801))
            XCTAssertEqual(history.storage, .balanced)
            try FileManager.default.removeItem(at: archive.directory)
            try history.flush(now: 1802)
            XCTAssertFalse(history.hasPending)
            XCTAssertNil(history.warning)
        }
    }
}

extension MonitorTests {
    func testHiddenRecorderKeepsSampling() throws {
        try withArchive { archive in
            let recorder = Recorder(directory: archive.directory, detail: .detailed, storage: .memory)
            let received = expectation(description: "Reveal after sampling without an observer")
            var finished = false
            recorder.start { report in
                guard !finished else { return }
                finished = true
                XCTAssertGreaterThanOrEqual(report.timeline.values.reduce(0) { $0 + $1.detailed }, 2)
                XCTAssertGreaterThan(report.readable, 0)
                received.fulfill()
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
                recorder.observe(visible: true, day: nil)
            }
            wait(for: [received], timeout: 6)
            recorder.observe(visible: false, day: nil)
            try recorder.flush()
            XCTAssertFalse(FileManager.default.fileExists(atPath: archive.directory.path))
        }
    }
}

extension MonitorTests {
    func testDamagedBatchDoesNotHideOtherSamples() throws {
        try withArchive { archive in
            var sample = Bucket()
            sample.disk = 2048
            try archive.save([300: sample])
            let url = archive.directory.appendingPathComponent("600-600-\(UUID()).dwm")
            try Data([0, 1, 2, 3]).write(to: url)
            let history = History(storage: .memory, archive: archive, now: 700)
            XCTAssertEqual(history.day(0..<1000, now: 700)[300]?.disk, 2048)
            XCTAssertNotNil(history.readWarning)
        }
    }
}

extension MonitorTests {
    func testManualSaveAndExitOnlyPersistNewSamples() throws {
        try withArchive { archive in
            let history = History(storage: .memory, archive: archive, now: 0)
            var value = Bucket()
            value.disk = 100
            history.add(value, now: 1)
            XCTAssertFalse(try history.flush(now: 2))
            XCTAssertTrue(try history.flush(now: 3, includeMemory: true))
            XCTAssertFalse(try history.flush(now: 4, includeMemory: true))
            XCTAssertEqual(history.storage, .memory)
            XCTAssertEqual(history.recent(now: 5)[1]?.disk, 100)
            XCTAssertEqual(history.day(0..<300, now: 5)[0]?.disk, 100)
            history.add(value, now: 6)
            try history.change(to: .balanced, now: 7)
            history.add(value, now: 8)
            XCTAssertEqual(history.day(0..<300, now: 9)[0]?.disk, 300)
            XCTAssertTrue(try history.flush(now: 10, includeMemory: true))
            XCTAssertEqual(try archive.load(range: 0..<300).0[0]?.disk, 300)
            XCTAssertEqual(history.day(0..<300, now: 11)[0]?.disk, 300)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: archive.directory.path).count, 2)
        }
    }

    func testFailedManualSaveCanRetry() throws {
        try withArchive { archive in
            try Data().write(to: archive.directory)
            let history = History(storage: .memory, archive: archive, now: 0)
            var value = Bucket()
            value.disk = 4096
            history.add(value, now: 10)
            XCTAssertThrowsError(try history.flush(now: 11, includeMemory: true))
            try FileManager.default.removeItem(at: archive.directory)
            XCTAssertTrue(try history.flush(now: 12, includeMemory: true))
            XCTAssertEqual(try archive.load(range: 0..<300).0[0]?.disk, 4096)
        }
    }
}
