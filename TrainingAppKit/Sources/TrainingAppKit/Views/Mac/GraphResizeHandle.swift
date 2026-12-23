#if os(macOS)
import SwiftUI

/// The split bar between the graphs and the calendar under them, dragged to share the window's height between the two. A
/// double-click gives the graphs their own height again.
struct GraphResizeHandle: View {
    /// The height the charts have now.
    let height: CGFloat
    let resize: (CGFloat) -> Void
    /// Back to the height that follows the window.
    let reset: () -> Void
    /// The height when the drag began: the drag's distance counts from there.
    @State private var startHeight: CGFloat?

    static let thickness: CGFloat = 11
    private static let step: CGFloat = 20

    var body: some View {
        // A bar with a grip, so the split can be seen and is easy to take hold of.
        ZStack {
            Color(nsColor: .controlBackgroundColor)
            Capsule()
                .fill(.tertiary)
                .frame(width: 44, height: 5)
        }
        .frame(height: Self.thickness)
        .overlay(alignment: .top) { Divider() }
        .overlay(alignment: .bottom) { Divider() }
        .contentShape(Rectangle())
        .pointerStyle(.rowResize)
        .onTapGesture(count: 2, perform: reset)
        .gesture(
            // In window coordinates: the handle itself moves with the height.
            DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { value in
                    let start = startHeight ?? height
                    startHeight = start
                    resize(start + value.translation.height)
                }
                .onEnded { _ in startHeight = nil }
        )
        .accessibilityElement()
        .accessibilityLabel("Graph height")
        .accessibilityValue("\(Int(height)) points")
        .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: resize(height + Self.step)
                case .decrement: resize(height - Self.step)
                @unknown default: break
                }
            }
        .help("Drag to resize the graphs; double-click to reset")
    }
}
#endif
