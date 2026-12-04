#if os(macOS)
import SwiftUI

/// A panel with a draggable edge left of the main content (MAC-104).
///
/// A view of its own so that dragging the edge, or resizing the window, evaluates only this body: the
/// panel and the content are made by the caller and not made again, and the calendar's weeks are not
/// worked out anew for every width passed through.
struct ResizableLeadingPanel<Panel: View, Content: View>: View {
    let isShown: Bool
    /// What the content needs at least; the panel never takes it.
    let contentMinWidth: CGFloat
    private let panel: Panel
    private let content: Content
    /// The width the panel was dragged to; a narrower window shows it narrower.
    @AppStorage("workoutLibraryWidth") private var width = 230.0
    /// The width of the panel and the content together.
    @State private var totalWidth = CGFloat.infinity

    init(
        isShown: Bool, contentMinWidth: CGFloat,
        @ViewBuilder panel: () -> Panel, @ViewBuilder content: () -> Content
    ) {
        self.isShown = isShown
        self.contentMinWidth = contentMinWidth
        self.panel = panel()
        self.content = content()
    }

    private func shownWidth(_ width: CGFloat) -> CGFloat {
        PanelWidth.clamped(width, to: PanelWidth.library, available: totalWidth - contentMinWidth)
    }

    var body: some View {
        HStack(spacing: 0) {
            if isShown {
                panel
                    .frame(width: shownWidth(width))
                PanelResizeHandle(width: shownWidth(width)) { width = shownWidth($0) }
            }
            content
                .frame(minWidth: contentMinWidth)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { totalWidth = $0 }
    }
}
#endif
