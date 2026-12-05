#if os(macOS)
import SwiftUI

/// A rounded search field with a magnifying glass and, once something is typed, an x that clears it, as
/// Esc does.
///
/// Not an `NSSearchField`: its ground is darker than the sidebar it stands on in dark mode, and can't be
/// changed. This one is lighter than what it stands on.
struct MacSearchField: View {
    let prompt: String
    @Binding var text: String
    @FocusState private var isFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            TextField(prompt, text: $text, prompt: Text(prompt))
                .textFieldStyle(.plain)
                .labelsHidden()
                .accessibilityLabel(prompt)
                .focused($isFocused)
                // With nothing to clear, Esc is left to the view around: the chooser's Cancel.
                .onKeyPress(.escape) {
                    guard !text.isEmpty else { return .ignored }
                    text = ""
                    return .handled
                }
            if !text.isEmpty {
                Button("Clear Search", systemImage: "xmark.circle.fill") {
                    text = ""
                    isFocused = true
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .help("Clear the search")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(Color.white.opacity(colorScheme == .dark ? 0.14 : 0.85), in: Capsule())
        .overlay {
            Capsule().strokeBorder(
                isFocused ? Color.accentColor : Color.primary.opacity(0.12), lineWidth: isFocused ? 2 : 1
            )
        }
        // A click anywhere on it, not only on the text, starts typing.
        .contentShape(Capsule())
        .onTapGesture { isFocused = true }
    }
}
#endif
