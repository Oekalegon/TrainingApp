#if os(macOS)
import AppKit
import SwiftUI

/// Gives the vertical scrolling over its area to the inspector's map before the content under the pointer: scrolling up
/// shrinks the map first, and scrolling down grows it again once the content is back at its top.
///
/// It reads the window's scroll events, since the tabs are lists and forms of their own and a header over them would
/// change their height while they scroll. An event it uses is consumed; every other one passes.
struct ScrollCollapseMonitor: NSViewRepresentable {
    /// Takes the event's vertical movement in points (negative scrolls the content up) and whether what is under the
    /// pointer is at its top; returns whether it used it.
    var handler: (_ delta: CGFloat, _ atTop: Bool) -> Bool

    func makeNSView(context: Context) -> MonitorView {
        let view = MonitorView()
        view.handler = handler
        return view
    }

    func updateNSView(_ view: MonitorView, context: Context) { view.handler = handler }

    final class MonitorView: NSView {
        var handler: (CGFloat, Bool) -> Bool = { _, _ in false }
        private var monitor: Any?

        /// Points a notch of a mouse wheel counts for.
        private static let lineHeight: CGFloat = 12

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil, monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
                guard let self else { return event }
                return self.uses(event) ? nil : event
            }
        }

        private func uses(_ event: NSEvent) -> Bool {
            guard event.window === window, bounds.contains(convert(event.locationInWindow, from: nil)),
                  abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX) else { return false }
            let delta = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : Self.lineHeight)
            return handler(delta, isAtTop(under: event.locationInWindow))
        }

        /// Whether every scroll view under `point` shows the start of its content.
        private func isAtTop(under point: NSPoint) -> Bool {
            guard let content = window?.contentView else { return true }
            var view = content.hitTest(content.superview?.convert(point, from: nil) ?? point)
            while let current = view {
                if let scroll = current as? NSScrollView,
                   scroll.contentView.bounds.minY > 0.5 - scroll.contentInsets.top {
                    return false
                }
                view = current.superview
            }
            return true
        }
    }
}
#endif
