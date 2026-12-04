#if os(macOS)
import SwiftUI

/// The width of a panel that can be dragged wider or narrower.
enum PanelWidth {
    /// The narrowest and widest the workout library gets.
    static let library: ClosedRange<CGFloat> = 190...460

    /// `width` kept within `limits`, and within the `available` room when that is less than the upper limit.
    /// The lower limit wins over too little room.
    static func clamped(_ width: CGFloat, to limits: ClosedRange<CGFloat>, available: CGFloat = .infinity) -> CGFloat {
        max(limits.lowerBound, min(width, limits.upperBound, available))
    }
}

/// The line right of a panel, dragged to change the panel's width.
struct PanelResizeHandle: View {
    /// The width the panel has now.
    let width: CGFloat
    let resize: (CGFloat) -> Void
    /// The width when the drag began: the drag's distance counts from there.
    @State private var startWidth: CGFloat?

    private static let step: CGFloat = 20

    var body: some View {
        Divider()
            // Easier to hit than the line itself.
            .overlay {
                Color.clear
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    .pointerStyle(.columnResize)
                    .gesture(
                        // In window coordinates: the handle itself moves with the width.
                        DragGesture(minimumDistance: 1, coordinateSpace: .global)
                            .onChanged { value in
                                let start = startWidth ?? width
                                startWidth = start
                                resize(start + value.translation.width)
                            }
                            .onEnded { _ in startWidth = nil }
                    )
            }
            // Above the views on both sides, which would otherwise take half of the wider area.
            .zIndex(1)
            .accessibilityElement()
            .accessibilityLabel("Workout library width")
            .accessibilityValue("\(Int(width)) points")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: resize(width + Self.step)
                case .decrement: resize(width - Self.step)
                @unknown default: break
                }
            }
    }
}
#endif
