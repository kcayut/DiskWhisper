import XCTest
import SwiftUI
@testable import DiskCore
@testable import DiskMonitor

final class RankingTests: XCTestCase {
    private var bucket: Bucket {
        var data = Bucket()
        data.seconds = 100
        data.samples = 20
        data.writers = [
            "Agent 2": Writer(bytes: 2_000_000, peak: 20_000, peakTime: Date(timeIntervalSince1970: 200), active: 80),
            "Agent 10": Writer(bytes: 3_000_000, peak: 5_000, peakTime: Date(timeIntervalSince1970: 300), active: 10),
            "Safari": Writer(bytes: 1_000_000, peak: 50_000, peakTime: Date(timeIntervalSince1970: 100), active: 50)
        ]
        return data
    }

    func testSortBothDirectionsForAllColumns() {
        let expected: [ProcessOrder.Column: [String]] = [
            .name: ["Agent 2", "Agent 10", "Safari"],
            .bytes: ["Safari", "Agent 2", "Agent 10"],
            .peak: ["Agent 10", "Agent 2", "Safari"],
            .time: ["Safari", "Agent 2", "Agent 10"],
            .activity: ["Agent 10", "Safari", "Agent 2"]
        ]
        var order = ProcessOrder()
        XCTAssertEqual(order.column, .bytes)
        XCTAssertFalse(order.ascending)
        for column in ProcessOrder.Column.allCases {
            order.select(column)
            for _ in 0..<2 {
                let rows = ProcessFilters().rows(in: bucket, order: order)
                let keys = expected[column]!
                XCTAssertEqual(rows.map(\.key), order.ascending ? keys : keys.reversed())
                order.select(column)
            }
        }
    }

    func testNameSearchExclusionsAndCombinedBoundaries() {
        var filters = ProcessFilters()
        filters.query = " agent， SAF ,"
        filters.excluded = "10，Backup"
        filters.volume = RangeInput(lower: " 1 ", upper: "2")
        filters.peakUnit = .kb
        filters.peak = RangeInput(lower: "20", upper: "50")
        filters.activity = RangeInput(lower: "50", upper: "80")
        XCTAssertEqual(filters.advancedCount, 4)
        XCTAssertEqual(filters.rows(in: bucket, order: ProcessOrder()).map(\.key), ["Agent 2", "Safari"])
        filters.volume.upper = "1.5"
        XCTAssertEqual(filters.rows(in: bucket, order: ProcessOrder()).map(\.key), ["Safari"])
        filters.peak.lower = "51"
        XCTAssertNotNil(filters.error)
        filters = ProcessFilters()
        XCTAssertFalse(filters.active)
        XCTAssertEqual(filters.rows(in: bucket, order: ProcessOrder()).count, 3)
    }

    func testUnitsInvalidInputsAndZero() {
        for raw in ["NaN", "inf", "-1", "1.2.3", "bad"] {
            var filters = ProcessFilters()
            filters.volume.lower = raw
            XCTAssertNotNil(filters.error)
            XCTAssertTrue(filters.rows(in: bucket, order: ProcessOrder()).isEmpty)
        }
        var filters = ProcessFilters()
        filters.activity.upper = "101"
        XCTAssertNotNil(filters.error)
        filters.activity.upper = "0"
        XCTAssertNil(filters.error)
        XCTAssertTrue(filters.rows(in: bucket, order: ProcessOrder()).isEmpty)
        filters.activity = RangeInput()
        filters.volumeUnit = .gb
        filters.volume.lower = "0.003"
        filters.peakUnit = .bytes
        filters.peak.upper = "5000"
        XCTAssertEqual(filters.rows(in: bucket, order: ProcessOrder()).map(\.key), ["Agent 10"])
    }

    func testUpdatedSamplesKeepOrderAndFilter() {
        var data = bucket
        let order = ProcessOrder(column: .peak, ascending: false)
        var filter = ProcessFilters()
        filter.query = "Agent"
        func names() -> [String] { filter.rows(in: data, order: order).map(\.key) }
        XCTAssertEqual(names(), ["Agent 2", "Agent 10"])
        data.writers["Agent 10"]?.peak = 30_000
        XCTAssertEqual(names(), ["Agent 10", "Agent 2"])
        data.writers["Assistant"] = data.writers["Agent 10"]
        data.writers["Agent B"] = data.writers["Agent 10"]
        XCTAssertEqual(names(), ["Agent 10", "Agent B", "Agent 2"])
    }

    @MainActor func testFilterPanelSize() throws {
        _ = NSApplication.shared
        var filters = ProcessFilters()
        filters.excluded = "Helper"
        filters.peak = RangeInput(lower: "0.5", upper: "10")
        let view = NSHostingView(rootView: FilterPanel(filters: .constant(filters)).background(Color(nsColor: .windowBackgroundColor)))
        view.frame = NSRect(origin: .zero, size: view.fittingSize)
        view.layoutSubtreeIfNeeded()
        XCTAssertEqual(view.bounds.width, 374)
        XCTAssertLessThan(view.bounds.height, 340)
        if let output = ProcessInfo.processInfo.environment["DISK_MONITOR_PREVIEW"] {
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let url = URL(fileURLWithPath: output).deletingLastPathComponent().appendingPathComponent("filters.png")
            try image.representation(using: .png, properties: [:])?.write(to: url)
        }
    }
}
