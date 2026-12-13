import SwiftUI
import TrainingCore

/// The bars of a run's ``IntensityProfile`` as the background of its card (IOS-106): along the bottom edge over the
/// full width, width as time, height and colour as intensity. The bars are faint and greyed, so the figures over them
/// stay readable, and fainter for a run still to do. A solid strip along the card's bottom edge, under the figures,
/// shows their colours in full. With Differentiate Without Color on, the strip is also taller the harder it is.
///
/// Decorative: the card says the spread to VoiceOver.
struct IntensityProfileView: View {
    let profile: IntensityProfile
    let isPlanned: Bool

    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiateWithoutColor

    /// The tallest bar's height as a part of the card's.
    static let heightFraction = 0.6

    /// The height of a zone's strip: the same for every zone, unless colour mustn't be the only sign. Even the tallest
    /// stays within the card's padding, under the figures.
    static func stripHeight(of zone: HeartRateZone, differentiateWithoutColor: Bool) -> CGFloat {
        differentiateWithoutColor ? 10 * zone.barHeight : 5
    }
    /// How far a bar's colour is mixed towards grey above the strip.
    private static let greying = 0.5

    var body: some View {
        Canvas { context, size in
            let opacity = isPlanned ? HeartRateZone.plannedProfileOpacity : HeartRateZone.doneProfileOpacity
            // One path per zone, so that bars of a zone that touch show no seam.
            for zone in HeartRateZone.allCases {
                var bars = Path()
                var strip = Path()
                let stripHeight = Self.stripHeight(of: zone, differentiateWithoutColor: differentiateWithoutColor)
                let height = size.height * Self.heightFraction * zone.barHeight
                for bar in profile.bars where bar.zone == zone {
                    let rect = CGRect(
                        x: bar.start * size.width, y: size.height - height,
                        width: bar.width * size.width, height: height
                    )
                    bars.addRect(rect)
                    strip.addRect(CGRect(
                        x: rect.minX, y: size.height - stripHeight, width: rect.width, height: stripHeight
                    ))
                }
                context.fill(bars, with: .color(zone.color.mix(with: .gray, by: Self.greying).opacity(opacity)))
                context.fill(strip, with: .color(zone.color))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
