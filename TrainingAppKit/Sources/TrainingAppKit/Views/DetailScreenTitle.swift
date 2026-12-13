import SwiftUI

extension EnvironmentValues {
    /// Whether the detail screens below are shown as tabs of the Mac's workout info panel (MAC-112), which names them
    /// itself; their title would otherwise become the window's.
    @Entry var isInWorkoutInfoPanel = false
}

extension View {
    /// The navigation title of a detail screen pushed on the iPhone, or shown in a sheet; none in the Mac's info panel.
    func detailScreenTitle(_ title: String) -> some View {
        modifier(DetailScreenTitle(title: title))
    }
}

private struct DetailScreenTitle: ViewModifier {
    let title: String
    @Environment(\.isInWorkoutInfoPanel) private var isInWorkoutInfoPanel

    func body(content: Content) -> some View {
        if isInWorkoutInfoPanel {
            content
        } else {
            content.navigationTitle(title)
        }
    }
}

extension View {
    /// A section footer in full: a Mac list cuts a footer to one line otherwise, as in the info panel's tabs (MAC-112), so
    /// there it keeps room for a few lines.
    ///
    /// - Parameter lines: The lines kept for it on the Mac, empty where it is shorter.
    func wrapsInListFooter(lines: Int = 3) -> some View {
        #if os(macOS)
        lineLimit(lines, reservesSpace: true)
        #else
        self
        #endif
    }
}
