import AppKit
import XCTest
@testable import DiskMonitor

final class ViewportTests: XCTestCase {
    @MainActor func testWidthTracksViewportAndVerticalScrollReachesFooter() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        NSApp.finishLaunching()
        let app = AppDelegate()
        app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
        app.show()
        let window = try XCTUnwrap(app.window)
        defer {
            window.close()
            app.applicationWillTerminate(Notification(name: NSApplication.willTerminateNotification))
        }
        XCTAssertLessThanOrEqual(window.contentMinSize.width, 560)
        XCTAssertLessThanOrEqual(window.contentMinSize.height, 400)
        let scroll = try XCTUnwrap(window.contentView as? NSScrollView)
        let document = try XCTUnwrap(scroll.documentView)
        func resize(_ width: Int, _ height: Int, horizontal: Bool, vertical: Bool) {
            window.setContentSize(NSSize(width: width, height: height))
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            scroll.layoutSubtreeIfNeeded()
            let visible = scroll.documentVisibleRect
            XCTAssertEqual(scroll.bounds.width, CGFloat(width), accuracy: 1)
            if height == 400 { XCTAssertEqual(scroll.bounds.height, 400, accuracy: 1) }
            XCTAssertEqual(document.bounds.width > visible.width + 1, horizontal)
            XCTAssertEqual(document.bounds.height > visible.height + 1, vertical)
            XCTAssertEqual(scroll.horizontalScroller?.isHidden == false && scroll.hasHorizontalScroller, horizontal)
            XCTAssertEqual(scroll.verticalScroller?.isHidden == false && scroll.hasVerticalScroller, vertical)
        }
        resize(850, 670, horizontal: false, vertical: false)
        resize(560, 650, horizontal: false, vertical: false)
        resize(759, 600, horizontal: false, vertical: true)
        XCTAssertEqual(document.bounds.height, 650)
        resize(760, 650, horizontal: false, vertical: false)
        resize(775, 400, horizontal: false, vertical: true)
        XCTAssertEqual(document.bounds.height, DashboardViewport.requiredHeight(scroll.contentSize.width))
        resize(910, 400, horizontal: false, vertical: true)
        resize(560, 400, horizontal: false, vertical: true)
        func capture(_ name: String) throws {
            guard let path = ProcessInfo.processInfo.environment["DISK_MONITOR_UX"] else { return }
            let bitmap = try XCTUnwrap(scroll.bitmapImageRepForCachingDisplay(in: scroll.bounds))
            scroll.cacheDisplay(in: scroll.bounds, to: bitmap)
            try bitmap.representation(using: .png, properties: [:])?.write(
                to: URL(fileURLWithPath: path).appendingPathComponent(name + ".png"))
        }
        XCTAssertEqual(scroll.documentVisibleRect.origin, .zero)
        try capture("small-top")
        XCTAssertEqual(scroll.scrollerStyle, .legacy)
        XCTAssertTrue(document.isFlipped)
        do {
            let bar = try XCTUnwrap(scroll.verticalScroller)
            XCTAssertTrue(bar.isEnabled)
            XCTAssertGreaterThan(bar.knobProportion, 0)
            XCTAssertLessThan(bar.knobProportion, 1)
            XCTAssertGreaterThan(bar.alphaValue, 0)
            XCTAssertFalse(bar.rect(for: .knob).isEmpty)
        }
        let end = NSPoint(x: document.bounds.maxX - scroll.contentSize.width,
                          y: document.bounds.maxY - scroll.contentSize.height)
        scroll.contentView.scroll(to: end)
        scroll.reflectScrolledClipView(scroll.contentView)
        XCTAssertEqual(scroll.documentVisibleRect.maxX, document.bounds.maxX, accuracy: 1)
        XCTAssertEqual(scroll.documentVisibleRect.maxY, document.bounds.maxY, accuracy: 1)
        try capture("small-end")
        resize(950, 740, horizontal: false, vertical: false)
        XCTAssertEqual(scroll.documentVisibleRect.origin, .zero)
        XCTAssertEqual(document.bounds.size, scroll.contentSize)
    }
}
