import SwiftUI

extension View {
    /// In a card's title row, aligned on the first text baseline: puts the top of this view level with the top of
    /// the name's capitals (IOS-101).
    func topLevelWithTitle() -> some View {
        modifier(TopLevelWithTitle())
    }
}

private struct TopLevelWithTitle: ViewModifier {
    @ScaledMetric(relativeTo: .body) private var capHeight = WorkoutCardStyle.titleCapHeight

    func body(content: Content) -> some View {
        content.alignmentGuide(.firstTextBaseline) { $0[.top] + capHeight }
    }
}
