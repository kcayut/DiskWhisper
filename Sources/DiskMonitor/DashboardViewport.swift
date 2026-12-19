import AppKit
import SwiftUI

// Let AppKit handle tracking and accessibility. Draw a contrasting thumb even
// when the system prefers fading overlay scrollers on a trackpad.
private final class DashboardScroller: NSScroller {
    override func draw(_ dirtyRect: NSRect) {
        let track = bounds
        NSColor.windowBackgroundColor.setFill()
        track.fill()
        guard isEnabled else { return }
        let thumb = rect(for: .knob).insetBy(dx: 3, dy: 3)
        guard !thumb.isEmpty else { return }
        NSColor.labelColor.withAlphaComponent(0.48).setFill()
        NSBezierPath(roundedRect: thumb, xRadius: 5, yRadius: 5).fill()
    }
}

// Keep text and controls at their readable size. The clip view can be much smaller
// than the SwiftUI document, and the process list retains its own vertical scroll.
final class DashboardViewport: NSScrollView {
    static let initial = NSSize(width: 850, height: 670)
    static let canvas = NSSize(width: 740, height: 630)
    static let minimum = NSSize(width: 560, height: 400)

    init(model: Model) {
        super.init(frame: NSRect(origin: .zero, size: Self.initial))
        borderType = .noBorder
        backgroundColor = .windowBackgroundColor
        scrollerStyle = .legacy
        horizontalScroller = DashboardScroller(frame: NSRect(x: 0, y: 0, width: 100, height: 17))
        verticalScroller = DashboardScroller(frame: NSRect(x: 0, y: 0, width: 17, height: 100))
        let dashboard = NSHostingView(rootView: Dashboard(model: model))
        dashboard.sizingOptions = []
        dashboard.frame = bounds
        documentView = dashboard
    }

    override func layout() {
        super.layout()
        guard let documentView else { return }
        // A non-overlay scroll bar uses space and can cause overflow on the other axis.
        let width = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
        var horizontal = bounds.width < Self.canvas.width
        var vertical = bounds.height < Self.canvas.height
        if vertical { horizontal = bounds.width - width < Self.canvas.width }
        if horizontal { vertical = bounds.height - width < Self.canvas.height }
        if hasHorizontalScroller != horizontal { hasHorizontalScroller = horizontal }
        if hasVerticalScroller != vertical { hasVerticalScroller = vertical }
        let size = NSSize(width: max(Self.canvas.width, contentSize.width),
                          height: max(Self.canvas.height, contentSize.height))
        if documentView.frame.size != size {
            documentView.setFrameSize(size)
            let visible = contentView.constrainBoundsRect(contentView.bounds)
            contentView.scroll(to: visible.origin)
            reflectScrolledClipView(contentView)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}
