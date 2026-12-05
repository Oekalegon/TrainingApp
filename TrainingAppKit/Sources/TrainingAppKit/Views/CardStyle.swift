import SwiftUI

/// The card of the redesign (IOS-101, `docs/design/ios-redesign.md`): one shape and set of surfaces for the
/// workout, race and form cards, applied with ``SwiftUICore/View/cardStyle(_:size:)``. The iPhone is dark only
/// (IOS-100), so its fixed greys are dark-mode values. The Mac calendar uses the same cards, smaller, with surfaces
/// that follow its light or dark appearance.
enum CardStyle {
    /// What a card stands for, which decides its surface.
    enum Kind: CaseIterable {
        /// Something that is there: a completed activity, a race, a figure.
        case filled
        /// A workout still to do: a darker surface inside a solid outline.
        case planned
        /// A planned workout whose day passed without it: no surface of its own, a thin solid outline.
        case missed
    }

    /// How much room a card has.
    enum Size {
        /// The iPhone's, as wide as the screen.
        case regular
        /// One day of the Mac calendar's grid.
        case compact

        var cornerRadius: CGFloat { self == .regular ? 20 : 10 }
        var horizontalPadding: CGFloat { self == .regular ? 16 : 6 }
        var verticalPadding: CGFloat { self == .regular ? 14 : 6 }
    }

    #if os(iOS)
    static let surface = Color(.secondarySystemGroupedBackground)
    static let plannedSurface = Color(red: 14 / 255, green: 14 / 255, blue: 16 / 255)
    static let plannedOutline = Color(red: 90 / 255, green: 90 / 255, blue: 96 / 255)
    private static let missedSurface = microCycleViewBackground
    #else
    // Tints of the text colour, so that they stand out on the calendar in light and in dark.
    static let surface = Color.primary.opacity(0.09)
    static let plannedSurface = Color.primary.opacity(0.03)
    static let plannedOutline = Color.primary.opacity(0.3)
    private static let missedSurface = Color.clear
    #endif

    static func fill(for kind: Kind) -> Color {
        switch kind {
        case .filled: surface
        case .planned: plannedSurface
        case .missed: missedSurface
        }
    }

    /// The outline's colour and line, or `nil` for a card without one.
    static func outline(for kind: Kind) -> (color: Color, style: StrokeStyle)? {
        switch kind {
        case .filled: nil
        case .planned: (plannedOutline, StrokeStyle(lineWidth: 1.5))
        case .missed: (Color.secondary, StrokeStyle(lineWidth: 0.5))
        }
    }
}

private struct CardStyleModifier<Backdrop: View>: ViewModifier {
    let kind: CardStyle.Kind
    let size: CardStyle.Size
    let backdrop: Backdrop

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: size.cornerRadius, style: .continuous)
    }

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, size.horizontalPadding)
            .padding(.vertical, size.verticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                // Kept to the card: a background otherwise runs on under the sidebars beside the Mac calendar.
                shape.fill(CardStyle.fill(for: kind))
                backdrop.clipShape(shape)
                if let outline = CardStyle.outline(for: kind) {
                    shape.strokeBorder(outline.color, style: outline.style)
                }
            }
            .contentShape(shape)
    }
}

extension View {
    /// Lays this view out as a card of the redesign (``CardStyle``): padded, as wide as it can be, on the surface of
    /// `kind`, and tappable over its whole shape.
    func cardStyle(_ kind: CardStyle.Kind = .filled, size: CardStyle.Size = .regular) -> some View {
        cardStyle(kind, size: size) { EmptyView() }
    }

    /// ``cardStyle(_:size:)`` with `backdrop` over the card's whole surface, behind this view and inside the card's
    /// shape and outline, such as a run's intensity profile (IOS-106).
    func cardStyle<Backdrop: View>(
        _ kind: CardStyle.Kind = .filled, size: CardStyle.Size = .regular, @ViewBuilder backdrop: () -> Backdrop
    ) -> some View {
        modifier(CardStyleModifier(kind: kind, size: size, backdrop: backdrop()))
    }
}
