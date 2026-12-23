#if os(macOS)
import AppKit
import Testing
@testable import TrainingAppKit

@MainActor
struct ScrollCollapseMonitorTests {
    private final class Flipped: NSView {
        override var isFlipped: Bool { true }
    }

    private func scrollView() -> NSScrollView {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 100, height: 100))
        scroll.documentView = Flipped(frame: NSRect(x: 0, y: 0, width: 100, height: 300))
        return scroll
    }

    @Test func scrollsAsFarAsTheContentGoesAndKnowsTheTop() {
        typealias Monitor = ScrollCollapseMonitor.MonitorView
        let scroll = scrollView()
        #expect(Monitor.isAtTop(scroll))
        #expect(Monitor.overflow(scroll) == scroll.documentView!.frame.height - scroll.contentView.bounds.height)
        #expect(!Monitor.scroll(scroll, by: 30))
        #expect(Monitor.scroll(scroll, by: -30))
        #expect(!Monitor.isAtTop(scroll))
        #expect(Monitor.scroll(scroll, by: 500))
        #expect(Monitor.isAtTop(scroll))
    }
}
#endif
