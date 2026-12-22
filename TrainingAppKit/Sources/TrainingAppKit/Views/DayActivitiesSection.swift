import SwiftUI
import TrainingCore

/// The week view's own background, a grey distinct from the cards on it, which read as raised. Not `private`:
/// `MicroCycleView` sets it as the screen's background, and a missed workout's card takes it.
#if os(iOS)
let microCycleViewBackground = Color(.systemGroupedBackground)
#else
// This view only ever ships on iOS; the fallback exists purely so TrainingAppKit (built for both
// iOS and macOS, per Package.swift) still compiles on macOS, e.g. for host-side tooling/tests.
let microCycleViewBackground = Color(white: 0.93)
#endif

/// Renders one day of the week view's workouts list (IOS-107, design doc §2.1): the day's header, then its races,
/// completed activities and planned workouts as cards across the full width. Only days with one of those get a section
/// — see `MicroCycleViewModel.workoutDays(for:)`.
///
/// Deliberately holds no local `@State`: the sections of a neighbouring period are rebuilt as the period changes, so
/// any state added here (an expand/collapse toggle, say) would be reset by a swipe.
struct DayActivitiesSection: View {
    let day: MicroCycleViewModel.WorkoutDay
    /// Whether the day is today, in the athlete's calendar — highlights its header.
    let isToday: Bool
    /// Everything an activity's card shows beyond the activity itself — TRIMP, overlap badge,
    /// intensity, the linked plan's expected values, a run's intensity profile — see `MicroCycleViewModel.activityCardContent(for:)`.
    let activityCard: (Activity) -> MicroCycleViewModel.ActivityCardContent
    /// Everything a planned activity's card shows beyond the plan itself — its summary (MVP2-37),
    /// intensity, whether it was missed, a run's intensity profile — see `MicroCycleViewModel.plannedCardContent(for:asOf:)`.
    let plannedCard: (PlannedActivity) -> MicroCycleViewModel.PlannedCardContent
    /// The athlete's timezone — every date here is formatted with this, not the device's default,
    /// so the dates/times shown agree with how `MicroCycleViewModel` grouped them into this day in the
    /// first place.
    let timeZone: TimeZone
    /// Called when a completed activity's card is tapped — `MicroCycleView` presents it in a detail
    /// sheet, not a navigation push, so this hands back the tapped `Activity` rather than this
    /// view building a `NavigationLink` itself.
    let onSelectActivity: (Activity) -> Void
    /// Called when a planned activity's card is tapped (MVP2-38) — `MicroCycleView` pushes the
    /// planned-workout detail screen, the same hand-back-the-value pattern as `onSelectActivity`.
    let onSelectPlan: (PlannedActivity) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            DayHeaderTitle(date: day.date, isToday: isToday, timeZone: timeZone)

            ForEach(day.races) { race in
                RaceCard(race: race)
            }

            ForEach(day.activities) { activity in
                WorkoutCard(
                    model: .done(activity, content: activityCard(activity), timeZone: timeZone),
                    onSelect: { onSelectActivity(activity) }
                )
            }
            ForEach(day.plans) { plan in
                WorkoutCard(model: .planned(plannedCard(plan)), onSelect: { onSelectPlan(plan) })
            }
        }
        .padding(.bottom, 20)
    }
}

/// The section header of one day of the list: the day's name, in the accent colour when it's today, and at the
/// trailing end its date, "4 December", in the secondary colour.
struct DayHeaderTitle: View {
    let date: Date
    let isToday: Bool
    let timeZone: TimeZone

    /// "Friday".
    static func nameText(_ date: Date, timeZone: TimeZone, locale: Locale = .current) -> String {
        date.formatted(format(timeZone: timeZone, locale: locale).weekday(.wide))
    }

    /// "4 December", or "December 4" where the locale writes it so.
    static func dateText(_ date: Date, timeZone: TimeZone, locale: Locale = .current) -> String {
        date.formatted(format(timeZone: timeZone, locale: locale).day().month(.wide))
    }

    private static func format(timeZone: TimeZone, locale: Locale) -> Date.FormatStyle {
        Date.FormatStyle(locale: locale, timeZone: timeZone)
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(Self.nameText(date, timeZone: timeZone))
                .appFont(.title3.bold())
                .foregroundStyle(isToday ? Color.accentColor : Color.primary)
            Spacer()
            Text(Self.dateText(date, timeZone: timeZone))
                .appFont(.subheadline)
                .foregroundStyle(.secondary)
        }
        .lineLimit(1)
        // One header: "Friday, 4 December".
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        // The colour alone would not say it.
        .accessibilityValue(isToday ? "Today" : "")
    }
}
