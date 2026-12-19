import XCTest
@testable import DiskCore
@testable import DiskMonitor

final class CounterTests: XCTestCase {
    func testAbsoluteAndIntervalAreSeparate() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var b = Bucket()
        b.disk = 720_000_000
        b.samples = 1
        b.seconds = 5
        let report = Report(timestamp: now, day: nil, listed: 1, readable: 1,
                            deviceCounter: 54_516_379_648, warning: nil,
                            timeline: [Int(now.timeIntervalSince1970): b], pending: false)
        let plot = PlotData(report, day: nil)
        XCTAssertEqual(report.deviceCounter, 54_516_379_648)
        XCTAssertEqual(plot.total.disk, 720_000_000)
        XCTAssertEqual(plot.slots.last?.value.disk, 720_000_000)
        XCTAssertTrue(report.deviceAvailable)
        let unavailable = Report(timestamp: now, day: nil, listed: 1, readable: 1,
                                 deviceCounter: nil, warning: nil, timeline: [:], pending: false)
        XCTAssertFalse(unavailable.deviceAvailable)
        XCTAssertNil(unavailable.deviceCounter)
    }

    @MainActor func testRealCounterDifferenceMatchesLivePlot() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let recorder = Recorder(directory: directory, detail: .detailed, storage: .memory)
        let seconds = ProcessInfo.processInfo.environment["DW_VERIFY_INTERVAL"] == "1" ? 15 : 3
        let done = expectation(description: "連續取樣與裝置增量核對")
        var start: UInt64?
        var finished = false
        recorder.start { _ in }
        recorder.observeSummary { report in
            guard !finished, let raw = report.deviceCounter else { return }
            if start == nil {
                XCTAssertTrue(report.timeline.isEmpty)
                start = raw
                return
            }
            let plot = PlotData(report, day: nil)
            guard plot.total.samples >= seconds, let first = start else { return }
            finished = true
            print("disk0 interval check", first, raw, raw - first, "plot", plot.total.disk ?? 0,
                  "time", plot.total.seconds)
            XCTAssertGreaterThanOrEqual(raw, first)
            XCTAssertEqual(plot.total.disk, raw - first)
            XCTAssertFalse(FileManager.default.fileExists(atPath: directory.path))
            done.fulfill()
        }
        wait(for: [done], timeout: Double(seconds + 6))
        recorder.observeSummary(nil)
    }
}
