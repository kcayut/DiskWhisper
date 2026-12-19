import XCTest
import AppKit
import SwiftUI
@testable import DiskMonitor

final class DashboardTests: XCTestCase {
    @MainActor func testDashboard() throws {
        _ = NSApplication.shared
        let model = Model()
        model.visible = true
        let view = NSHostingView(rootView: Dashboard(model: model))
        view.frame = NSRect(x: 0, y: 0, width: 850, height: 670)
        RunLoop.main.run(until: Date().addingTimeInterval(5.6))
        view.layoutSubtreeIfNeeded()
        XCTAssertFalse(try XCTUnwrap(model.report).timeline.isEmpty)
        XCTAssertLessThanOrEqual(view.fittingSize.width, 850)
        XCTAssertLessThanOrEqual(view.fittingSize.height, 670)
        if let output = ProcessInfo.processInfo.environment["DISK_MONITOR_PREVIEW"] {
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            try image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: output))
        }
        model.visible = false
    }
}

extension DashboardTests {
    @MainActor func testSummaryAndExit() throws {
        _ = NSApplication.shared
        let id = UUID().uuidString
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(id)
        let preferences = try XCTUnwrap(UserDefaults(suiteName: id))
        defer {
            preferences.removePersistentDomain(forName: id)
            try? FileManager.default.removeItem(at: root)
        }
        preferences.set("詳細", forKey: "detail")
        let model = Model(directory: root, defaults: preferences)
        XCTAssertTrue(model.saveMemoryOnExit)
        let summary = SummaryModel()
        model.day = Date().addingTimeInterval(-86400)
        model.visible = true
        model.observeSummary { summary.report = $0 }
        let view = NSHostingView(rootView: SummaryView(model: model, summary: summary, showDetails: {}).background(Color(nsColor: .windowBackgroundColor)))
        view.frame = NSRect(origin: .zero, size: SummaryView.size)
        RunLoop.main.run(until: Date().addingTimeInterval(2.3))
        view.layoutSubtreeIfNeeded()
        XCTAssertTrue(try XCTUnwrap(model.report).timeline.isEmpty)
        XCTAssertFalse(try XCTUnwrap(summary.report).timeline.isEmpty)
        XCTAssertEqual(view.fittingSize, SummaryView.size)
        if let output = ProcessInfo.processInfo.environment["DISK_MONITOR_PREVIEW"] {
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            let url = URL(fileURLWithPath: output).deletingLastPathComponent().appendingPathComponent("summary.png")
            try image.representation(using: .png, properties: [:])?.write(to: url)
        }
        model.observeSummary(nil)
        model.visible = false
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        model.saveNow()
        XCTAssertNil(model.error)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).count, 1)
        model.saveMemoryOnExit = false
        XCTAssertFalse(try model.finish { .cancel })
        XCTAssertTrue(try model.finish { .discard })
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).count, 1)
        model.saveMemoryOnExit = true
        XCTAssertTrue(try model.finish { XCTFail("automatic save should not prompt"); return .cancel })
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: root.path).count, 2)
    }
}

extension DashboardTests {
    @MainActor func testStatusItemLifecycle() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        NSApp.finishLaunching()
        let delegate = AppDelegate()
        delegate.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        defer {
            delegate.window?.close()
            delegate.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        }
        XCTAssertNil(delegate.window)
        XCTAssertFalse(delegate.popover.isShown)
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        delegate.showSummary()
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        XCTAssertTrue(delegate.popover.isShown)
        XCTAssertEqual(delegate.popover.behavior, .transient)
        let controller = try XCTUnwrap(delegate.popover.contentViewController as? NSHostingController<SummaryView>)
        XCTAssertNotNil(controller.rootView.summary.report)
        XCTAssertNil(delegate.window)
        delegate.popover.performClose(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        XCTAssertFalse(delegate.popover.isShown)
        XCTAssertNil(delegate.popover.contentViewController)
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        delegate.showSummary()
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        XCTAssertTrue(delegate.popover.isShown)
        delegate.show()
        XCTAssertFalse(delegate.popover.isShown)
        let details = try XCTUnwrap(delegate.window)
        XCTAssertTrue(details.isVisible)
        details.close()
        XCTAssertFalse(details.isVisible)
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        delegate.showSummary()
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        XCTAssertTrue(delegate.popover.isShown)
        XCTAssertFalse(details.isVisible)
    }
}
