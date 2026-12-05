import SwiftUI

/// The card of the iPhone redesign (IOS-101, `docs/design/ios-redesign.md`): one shape and set of surfaces for the
/// workout, race and form cards, applied with ``SwiftUICore/View/cardStyle(_:)``. The iPhone is dark only (IOS-100), so
/// the fixed greys here are dark-mode values; the Mac does not use these cards.
enum CardStyle {
    /// What a card stands for, which decides its surface.
    enum Kind: CaseIterable {
        /// Something that is there: a completed activity, a race, a figure.
        case filled
        /// A workout still to do: a darker surface inside a dashed outline.
        case planned
        /// A planned workout whose day passed without it: no surface of its own, a thin solid outline.
        case missed
    }

    static let cornerRadius: CGFloat = 20
    static let horizontalPadding: CGFloat = 16
    /// Also the top padding of the time label `DayActivitiesSection` sets beside a card, so the two first lines align.
    static let verticalPadding: CGFloat = 14

    #if os(iOS)
    static let surface = Color(.secondarySystemGroupedBackground)
    #else
    // Only so the package compiles on macOS; the Mac shows none of these cards.
    static let surface = Color.white
    #endif
    static let plannedSurface = Color(red: 14 / 255, green: 14 / 255, blue: 16 / 255)
    static let plannedOutline = Color(red: 90 / 255, green: 90 / 255, blue: 96 / 255)

    static func fill(for kind: Kind) -> Color {
        switch kind {
        case .filled: surface
        case .planned: plannedSurface
        case .missed: microCycleViewBackground
        }
    }

    /// The outline's colour and line, or `nil` for a card without one.
    static func outline(for kind: Kind) -> (color: Color, style: StrokeStyle)? {
        switch kind {
        case .filled: nil
        case .planned: (plannedOutline, StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        case .missed: (Color.secondary, StrokeStyle(lineWidth: 0.5))
        }
    }
}

private struct CardStyleModifier: ViewModifier {
    let kind: CardStyle.Kind

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: CardStyle.cornerRadius, style: .continuous)
    }

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, CardStyle.horizontalPadding)
            .padding(.vertical, CardStyle.verticalPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                shape.fill(CardStyle.fill(for: kind))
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
    func cardStyle(_ kind: CardStyle.Kind = .filled) -> some View {
        modifier(CardStyleModifier(kind: kind))
    }
}
