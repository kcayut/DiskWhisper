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
    static let breakpoint: CGFloat = 760
    static func requiredHeight(_ width: CGFloat) -> CGFloat {
        width < breakpoint ? 650 : 630
    }
    static let minimum = NSSize(width: 560, height: 400)

    init(model: Model) {
        super.init(frame: NSRect(origin: .zero, size: Self.initial))
        borderType = .noBorder
        backgroundColor = .windowBackgroundColor
        scrollerStyle = .legacy
        verticalScroller = DashboardScroller(frame: NSRect(x: 0, y: 0, width: 17, height: 100))
        let dashboard = NSHostingView(rootView: Dashboard(model: model))
        dashboard.sizingOptions = []
        dashboard.frame = bounds
        documentView = dashboard
    }

    override func layout() {
        super.layout()
        guard let documentView else { return }
        // Decide from the full width first so a legacy bar cannot keep itself visible.
        let vertical = bounds.height < Self.requiredHeight(bounds.width)
        if hasVerticalScroller != vertical { hasVerticalScroller = vertical }
        let size = NSSize(width: contentSize.width,
                          height: max(Self.requiredHeight(contentSize.width), contentSize.height))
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
