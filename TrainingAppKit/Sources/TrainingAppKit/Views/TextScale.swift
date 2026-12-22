import SwiftUI

/// The size of the Mac's text, set with View ▸ Make Text Bigger and Smaller. macOS has no Dynamic Type, so
/// the app scales its own fonts. On the iPhone this is always 1, and Dynamic Type does the work.
public enum TextScale {
    public static let key = "textScale"
    static let steps: [Double] = [0.8, 0.9, 1, 1.1, 1.2, 1.35, 1.5]

    /// The step above or below `scale`, or the last one there is.
    static func step(from scale: Double, up: Bool) -> Double {
        up
            ? steps.first { $0 > scale + 0.001 } ?? steps[steps.count - 1]
            : steps.last { $0 < scale - 0.001 } ?? steps[0]
    }
}

extension EnvironmentValues {
    /// How much larger or smaller than usual the app's text is.
    @Entry var textScale: CGFloat = 1
}

extension LocalizedStringKey.StringInterpolation {
    /// Catches a styled view inside a `Text`, which shows as its description on screen. `Text` itself has an
    /// interpolation of its own, which wins over this one; style it with `.font`, which keeps it a `Text`.
    @available(*, deprecated, message: "A view inside a Text shows its description; use .font, not .appFont")
    mutating func appendInterpolation<V: View>(_ view: V) {
        appendInterpolation(String(describing: view))
    }
}

private struct AppFont: ViewModifier {
    let font: Font
    @Environment(\.textScale) private var scale

    func body(content: Content) -> some View {
        content.font(scale == 1 ? font : font.scaled(by: scale))
    }
}

extension View {
    /// `font`, at the size of the app's text.
    func appFont(_ font: Font) -> some View {
        modifier(AppFont(font: font))
    }
}

#if os(macOS)
/// Gives its content the text size the athlete chose, and text without a font of its own that size too.
struct TextScaled: ViewModifier {
    @AppStorage(TextScale.key) private var scale = 1.0

    func body(content: Content) -> some View {
        content
            // Left alone at the usual size.
            .transformEnvironment(\.font) { font in
                if scale != 1 { font = (font ?? .body).scaled(by: scale) }
            }
            .environment(\.textScale, scale)
    }
}

/// Make Text Bigger, Smaller and Actual Size in the View menu, as Safari has them.
public struct TextSizeCommands: Commands {
    @AppStorage(TextScale.key) private var scale = 1.0

    public init() {}

    public var body: some Commands {
        CommandGroup(after: .toolbar) {
            Section {
                Button("Make Text Bigger") { scale = TextScale.step(from: scale, up: true) }
                    .keyboardShortcut("+")
                    .disabled(scale >= TextScale.steps[TextScale.steps.count - 1])
                Button("Make Text Smaller") { scale = TextScale.step(from: scale, up: false) }
                    .keyboardShortcut("-")
                    .disabled(scale <= TextScale.steps[0])
                Button("Actual Size") { scale = 1 }
                    .keyboardShortcut("0")
            }
        }
    }
}
#endif
