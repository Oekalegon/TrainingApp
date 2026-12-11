import SwiftUI

extension View {
    /// Makes a cell of a table's row highlight that row's stretch on the chart above when tapped, as a tap on a best
    /// effort does; with a row highlighted the others are dimmed. On a `GridRow` it reaches every cell.
    ///
    /// - Parameters:
    ///   - id: The row.
    ///   - highlighted: The row highlighted now; tapping it again clears that.
    ///   - isEnabled: Whether the row has a stretch to show.
    func highlightsStretch(_ id: Int, of highlighted: Binding<Int?>, isEnabled: Bool = true) -> some View {
        opacity(highlighted.wrappedValue == nil || highlighted.wrappedValue == id ? 1 : 0.4)
            // Out to the middle of the gaps around the cell, so there is little of the row that can't be tapped.
            .contentShape(Rectangle().inset(by: -6))
            .onTapGesture {
                guard isEnabled else { return }
                highlighted.wrappedValue = highlighted.wrappedValue == id ? nil : id
            }
    }

    /// The same for VoiceOver, on the one element that reads the row.
    func highlightsStretchAccessibly(_ id: Int, of highlighted: Binding<Int?>, isEnabled: Bool = true) -> some View {
        accessibilityAddTraits(isEnabled ? .isButton : [])
            .accessibilityAddTraits(highlighted.wrappedValue == id ? .isSelected : [])
            .accessibilityAction {
                guard isEnabled else { return }
                highlighted.wrappedValue = highlighted.wrappedValue == id ? nil : id
            }
    }
}
