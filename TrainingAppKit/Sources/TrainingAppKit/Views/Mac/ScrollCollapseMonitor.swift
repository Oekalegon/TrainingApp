#if os(macOS)
import AppKit
import SwiftUI

/// Gives the vertical scrolling over its area to the inspector's map before the content under the pointer: scrolling up
/// shrinks the map first, and scrolling down grows it again once the content is back at its top.
///
/// It reads the window's scroll events, since the tabs are lists and forms of their own and a header over them would
/// change their height while they scroll. It takes every vertical one, the start of a swipe included, and moves the
/// content itself: a list that is given the start of a swipe reads the rest of it from the queue, past this monitor.
struct ScrollCollapseMonitor: NSViewRepresentable {
    /// Takes the event's vertical movement in points (negative scrolls the content up), whether what is under the
    /// pointer is at its top and how far that content can scroll; returns whether the map used it, or `nil` without a map, when the event is left alone.
    var handler: (_ delta: CGFloat, _ atTop: Bool, _ overflow: CGFloat) -> Bool?

    func makeNSView(context: Context) -> MonitorView {
        let view = MonitorView()
        view.handler = handler
        return view
    }

    func updateNSView(_ view: MonitorView, context: Context) { view.handler = handler }

    final class MonitorView: NSView {
        var handler: (CGFloat, Bool, CGFloat) -> Bool? = { _, _, _ in nil }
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
                  abs(event.scrollingDeltaY) >= abs(event.scrollingDeltaX) else { return false }
            let delta = event.scrollingDeltaY * (event.hasPreciseScrollingDeltas ? 1 : Self.lineHeight)
            return apply(delta, at: event.locationInWindow)
        }

        /// Moves the map, or else the content under `point` (in the window), by `delta`; `false` without a map.
        func apply(_ delta: CGFloat, at point: NSPoint) -> Bool {
            let scrolls = scrollViews(for: point)
            let overflow = scrolls.map(Self.overflow).max() ?? 0
            guard let usedByMap = handler(delta, scrolls.allSatisfy(Self.isAtTop), overflow) else { return false }
            if !usedByMap, delta != 0 {
                // The innermost one that has somewhere to go.
                _ = scrolls.first { Self.scroll($0, by: delta) }
            }
            return true
        }

        /// The scroll views a scroll at `point` is for: those under it, or over the map and the tab bar, where there
        /// are none, those of the tab's content below, so the pointer's place makes no difference.
        private func scrollViews(for point: NSPoint) -> [NSScrollView] {
            let under = scrollViews(under: point)
            if !under.isEmpty { return under }
            // Heights above the panel's bottom, where the content is.
            for height: CGFloat in [40, 120, 240] {
                let y = isFlipped ? bounds.maxY - height : bounds.minY + height
                let below = scrollViews(under: convert(NSPoint(x: bounds.midX, y: y), to: nil))
                if !below.isEmpty { return below }
            }
            return []
        }

        /// The scroll views under `point`, the innermost first.
        private func scrollViews(under point: NSPoint) -> [NSScrollView] {
            guard let content = window?.contentView else { return [] }
            var view = content.hitTest(content.superview?.convert(point, from: nil) ?? point)
            var found: [NSScrollView] = []
            while let current = view {
                if let scroll = current as? NSScrollView { found.append(scroll) }
                view = current.superview
            }
            return found
        }

        /// Whether `scroll` shows the start of its content.
        static func isAtTop(_ scroll: NSScrollView) -> Bool {
            abs(scroll.contentView.bounds.minY - end(of: scroll, start: true)) < 0.5
        }

        /// How far `scroll` can move from one end of its content to the other; zero when it all fits.
        static func overflow(_ scroll: NSScrollView) -> CGFloat {
            abs(end(of: scroll, start: false) - end(of: scroll, start: true))
        }

        /// Where the clip view stops at the start or the end of the content.
        private static func end(of scroll: NSScrollView, start: Bool) -> CGFloat {
            let clip = scroll.contentView
            var far = clip.bounds
            far.origin.y = start == clip.isFlipped ? -1_000_000 : 1_000_000
            return clip.constrainBoundsRect(far).minY
        }

        /// Scrolls the content by `delta` points, as far as it goes; returns whether it moved.
        static func scroll(_ scroll: NSScrollView, by delta: CGFloat) -> Bool {
            let clip = scroll.contentView
            var target = clip.bounds
            target.origin.y += clip.isFlipped ? -delta : delta
            let origin = clip.constrainBoundsRect(target).origin
            guard abs(origin.y - clip.bounds.minY) >= 0.5 else { return false }
            clip.scroll(to: origin)
            scroll.reflectScrolledClipView(clip)
            scroll.flashScrollers()
            return true
        }
    }
}
#endif
