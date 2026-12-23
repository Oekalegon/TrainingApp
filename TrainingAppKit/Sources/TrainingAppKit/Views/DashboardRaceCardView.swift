import SwiftUI
import TrainingCore

/// The Dashboard's race card (IOS-111): the first race to come, with its date, distance and days to go, and its priority
/// at the trailing end as on the week screen's ``RaceCard``. Not tappable: there is no race detail yet.
struct DashboardRaceCardView: View {
    let race: Race
    let today: Date
    let timeZone: TimeZone

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    private var dateText: String {
        race.date.formatted(Date.FormatStyle(timeZone: timeZone).weekday(.abbreviated).day().month(.abbreviated).year())
    }

    /// "Sunday 28 February 2027", for VoiceOver, which would say the abbreviation as it is written.
    private var spokenDateText: String {
        race.date.formatted(Date.FormatStyle(timeZone: timeZone).weekday(.wide).day().month(.wide).year())
    }

    private var details: String {
        [dateText, WorkoutCardStyle.distanceText(meters: race.distanceMeters)].joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: WorkoutCardStyle.iconSpacing) {
            SportBadge(symbolName: "flag.checkered", kind: .done)
            VStack(alignment: .leading, spacing: 2) {
                Text(race.name)
                    .appFont(WorkoutCardStyle.titleFont)
                    .bold()
                Text(details)
                    .appFont(WorkoutCardStyle.detailFont)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Image(systemName: race.priority.markerSymbolName)
                    .appFont(WorkoutCardStyle.titleFont)
                    .accessibilityHidden(true)
                Text(race.daysToGoText(asOf: today, calendar: calendar))
                    .appFont(WorkoutCardStyle.detailFont)
                    .foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
        .cardStyle(.filled)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(race.priority.displayName) race: \(race.name)")
        .accessibilityValue("\(spokenDateText), \(WorkoutCardStyle.distanceText(meters: race.distanceMeters)), \(race.daysToGoText(asOf: today, calendar: calendar))")
    }
}
