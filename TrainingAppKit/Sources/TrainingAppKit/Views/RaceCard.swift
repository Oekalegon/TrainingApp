import SwiftUI
import TrainingCore

/// A race, rendered as a card under its day's weekday pill, laid out like `ActivityCard`'s
/// headline: a grey ``SportBadge`` with a flag, the race's name, and at the trailing end its priority as a
/// lettered circle (A primary, B secondary, C tertiary). Not tappable — there's no race detail sheet yet.
struct RaceCard: View {
    let race: Race

    var body: some View {
        HStack(spacing: TimelineCardStyle.iconSpacing) {
            SportBadge(symbolName: "flag.checkered", kind: .done)
            Text(race.name)
                .bold()
                .foregroundStyle(.primary)
            Spacer()
            Image(systemName: race.priority.markerSymbolName)
                .foregroundStyle(.primary)
                .accessibilityHidden(true)
        }
        .font(TimelineCardStyle.titleFont)
        .cardStyle(.filled)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(race.priority.displayName) race: \(race.name)")
    }
}
