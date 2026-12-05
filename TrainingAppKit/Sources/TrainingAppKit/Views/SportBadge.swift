import SwiftUI

/// The circle at the start of a workout card: the sport's symbol and the session's intensity in one (IOS-101). A done
/// workout's circle is filled with the intensity's colour; a planned one's is open, its ring and symbol in that
/// colour, so the two differ by shape and not by colour alone. Decorative: the card says sport and intensity itself.
struct SportBadge: View {
    enum Kind: CaseIterable {
        case done
        case planned
        /// A planned workout whose day passed without it: a grey open circle, whatever its intensity.
        case missed
    }

    /// What the circle and the symbol are drawn in.
    struct Colors: Equatable {
        /// The filled circle's colour; `nil` for an open circle.
        let fill: Color?
        /// The open circle's ring; `nil` for a filled circle.
        let ring: Color?
        let symbol: Color
    }

    let symbolName: String
    let kind: Kind
    /// The intensity's colour, or `nil` when it isn't known, which draws the badge in greys.
    var tint: Color? = nil
    /// Smaller in the Mac calendar.
    var diameter: CGFloat = size

    /// The circle's diameter on the iPhone. Fixed, so the cards' second lines can indent past it.
    nonisolated static let size: CGFloat = 36
    static let ringWidth: CGFloat = 1.5
    private static let symbolSize: CGFloat = 17
    private static let neutralFill = Color(red: 58 / 255, green: 58 / 255, blue: 62 / 255)

    static func colors(for kind: Kind, tint: Color?) -> Colors {
        switch kind {
        // Black on any of the intensity colours; white on the grey of an unknown intensity.
        case .done: Colors(fill: tint ?? neutralFill, ring: nil, symbol: tint == nil ? .white : .black)
        // Yellow in the shade of the figures, which on a light Mac window is dark enough to see as a thin ring.
        case .planned:
            Colors(fill: nil, ring: tint.map(openShade) ?? .secondary, symbol: tint.map(openShade) ?? .primary)
        case .missed: Colors(fill: nil, ring: .secondary, symbol: .secondary)
        }
    }

    private static func openShade(_ tint: Color) -> Color {
        tint == .yellow ? WorkoutColors.duration : tint
    }

    var body: some View {
        let colors = Self.colors(for: kind, tint: tint)
        ZStack {
            if let fill = colors.fill {
                Circle().fill(fill)
            }
            if let ring = colors.ring {
                Circle().strokeBorder(ring, lineWidth: Self.ringWidth)
            }
            Image(systemName: symbolName)
                .font(.system(size: Self.symbolSize * diameter / Self.size, weight: .semibold))
                .foregroundStyle(colors.symbol)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }
}
