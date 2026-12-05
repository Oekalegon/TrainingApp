import SwiftUI
import TrainingCore

/// Background for every un-highlighted pill/badge on the day list — `WeekdayPillView`'s own pill and each
/// `MetricPillView`'s label, so they read as one consistent pill style rather than two independently-tuned ones.
///
/// `Color.primary.opacity(_:)`, not a fixed grey, so it is "slightly lighter than whatever's behind it" on the dark
/// iPhone without a colour of its own to keep in step.
let unhighlightedPillBackground = Color.primary.opacity(0.06)

/// The week view's own background, a grey distinct from the cards on it, which read as raised. Not `private`:
/// `MicroCycleView` sets it as the day list's background, and a missed workout's card takes it.
#if os(iOS)
let microCycleViewBackground = Color(.systemGroupedBackground)
#else
// This view only ever ships on iOS; the fallback exists purely so TrainingAppKit (built for both
// iOS and macOS, per Package.swift) still compiles on macOS, e.g. for host-side tooling/tests.
let microCycleViewBackground = Color(white: 0.93)
#endif

/// Renders one day in the week view's day list (design doc §2.1, MVP1-39/MVP1-40/MVP1-41): a weekday pill with that
/// day's Load/Fitness/Fatigue/Form pills, and below it the day's races, completed activities and planned workouts as
/// cards across the full width. There is no timeline beside them (removed with IOS-101): the order of the days, each
/// under its pill, says when.
///
/// Every day in the displayed week gets a row, whether or not it has activities: a day with nothing shows its pill
/// alone, with no "rest day" text.
///
/// Deliberately holds no local `@State`: `MicroCycleView` recreates the scroll view a given week's rows
/// live in (via `.id(...)` on that week's first date) whenever the displayed week changes, so a
/// swipe resets scroll position instead of leaking it into the next week — any local state added
/// here (an expand/collapse toggle, say) would be silently reset by the same mechanism. If this
/// type ever needs its own state, that interaction needs accounting for first.
struct DayActivitiesSection: View {
    let date: Date
    /// Whether `date` is today, in the athlete's calendar — highlights the weekday pill.
    let isToday: Bool
    /// This day's CTL/ATL/TSB, shown as pills beside the weekday pill (MVP1-40) — `nil` before
    /// the first load, in which case no pill row renders (rather than a row of placeholder zeros).
    let metrics: FitnessMetrics?
    /// Whether this day's Form is an estimate (MVP2-8) — see
    /// `MicroCycleViewModel.dayMetrics(on:)`.
    let isFormProjected: Bool
    /// Whether this day's Load is an estimate (MVP2-127): an activity that day was
    /// scored from perceived effort — see `MicroCycleViewModel.dayMetrics(on:)`.
    let isLoadEstimated: Bool
    let activities: [Activity]
    /// This day's plans not yet matched to a completed activity — see `MicroCycleViewModel.pendingPlans(on:)`.
    let plans: [PlannedActivity]
    /// Races on this day, most important first — each renders as a `RaceCard` above the day's activities.
    let races: [Race]
    /// Everything an activity's card shows beyond the activity itself — TRIMP, overlap badge,
    /// intensity, the linked plan's expected values — see `MicroCycleViewModel.activityCardContent(for:)`.
    let activityCard: (Activity) -> MicroCycleViewModel.ActivityCardContent
    /// Everything a planned activity's card shows beyond the plan itself — its summary (MVP2-37),
    /// intensity, and whether it was missed — see `MicroCycleViewModel.plannedCardContent(for:asOf:)`.
    let plannedCard: (PlannedActivity) -> MicroCycleViewModel.PlannedCardContent
    /// The athlete's timezone — every date here is formatted with this, not the device's default,
    /// so the dates/times shown agree with how `MicroCycleViewModel` grouped them into this day in the
    /// first place.
    let timeZone: TimeZone
    /// Called when a completed activity's row is tapped — `MicroCycleView` presents it in a detail
    /// sheet, not a navigation push, so this hands back the tapped `Activity` rather than this
    /// view building a `NavigationLink` itself.
    let onSelectActivity: (Activity) -> Void
    /// Called when a planned activity's card is tapped (MVP2-38) — `MicroCycleView` presents the
    /// planned-workout detail sheet, the same hand-back-the-value pattern as `onSelectActivity`.
    let onSelectPlan: (PlannedActivity) -> Void
    /// Called when one of this row's Load/Fitness/Fatigue/Form pills is tapped (MVP1-45) —
    /// `MicroCycleView` opens the fitness metrics detail view showing just that metric's explanation.
    let onSelectMetric: (TrainingMetricKind) -> Void
    /// Whether the "add" button below is enabled — `false` for a day in the past (MVP2-15):
    /// planning a workout or race for a day that's already happened doesn't make sense, but the
    /// button itself still shows (rather than disappearing) since a past day is also where a
    /// future "log an activity that wasn't auto-imported" entry point would belong.
    let canAddWorkout: Bool
    /// Called when this day's "add" button is tapped (MVP2-15, MVP2-17, MVP2-22) — `MicroCycleView`
    /// presents `AddEntrySheet` defaulted to `date`, which offers the planned-workout/race choice
    /// itself via its own type picker rather than this button needing a dialog of its own.
    let onAddEntry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 12) {
                WeekdayPillView(date: date, isToday: isToday, timeZone: timeZone)
                if let metrics {
                    DayMetricsPillRow(
                        metrics: metrics, isFormProjected: isFormProjected, isLoadEstimated: isLoadEstimated,
                        showsOnlyForm: activities.isEmpty, onSelectMetric: onSelectMetric
                    )
                        .frame(maxWidth: .infinity, alignment: .trailing)
                } else {
                    Spacer()
                }
                Button(action: onAddEntry) {
                    Image(systemName: "plus.circle")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .disabled(!canAddWorkout)
                .opacity(canAddWorkout ? 1 : 0.35)
                .accessibilityLabel("Add")
            }

            ForEach(races) { race in
                RaceCard(race: race)
            }

            ForEach(activities) { activity in
                ActivityCard(
                    activity: activity,
                    content: activityCard(activity),
                    onSelect: { onSelectActivity(activity) }
                )
            }
            // `plans` is `MicroCycleViewModel.pendingPlans(on:)` — already minus plans a completed
            // activity's card above represents, so no empty row is laid out for those.
            ForEach(plans) { plan in
                PlannedActivityCard(
                    plan: plan,
                    content: plannedCard(plan),
                    onSelect: { onSelectPlan(plan) }
                )
            }
        }
        .padding(.bottom, 20)
    }
}

/// A weekday + day-of-month badge heading one day of the list (MVP1-39). Highlighted when it's today, so "today"
/// reads at a glance while scrolling.
struct WeekdayPillView: View {
    let date: Date
    let isToday: Bool
    let timeZone: TimeZone

    /// Weekday abbreviation + day-of-month, e.g. "Mon 9" — kept as one `Text` (rather than two
    /// stacked) so it fits on a single line at a small enough size to still read clearly inside
    /// the pill.
    private static func format(timeZone: TimeZone) -> Date.FormatStyle {
        var format = Date.FormatStyle.dateTime.weekday(.abbreviated).day()
        format.timeZone = timeZone
        return format
    }

    var body: some View {
        Text(date, format: Self.format(timeZone: timeZone))
            .font(.system(size: 11, weight: .regular, design: .default))
            .textCase(.uppercase)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .foregroundStyle(isToday ? Color.white : Color.primary)
            .background {
                Capsule().fill(isToday ? Color.accentColor : unhighlightedPillBackground)
            }
            // This pill is deliberately fixed-size (it's a small badge, not body text), so it
            // doesn't scale with the rest of the row at larger accessibility text sizes — capped
            // rather than left unbounded, so a maxed-out Dynamic Type setting can't blow the
            // pill's small footprint out to something that no longer reads as a compact badge.
            .dynamicTypeSize(.large)
    }
}

/// Load/CTL/ATL/TSB shown as compact value+icon pills beside a weekday row (design doc §2.1,
/// MVP1-40) — each metric's `TrainingMetricKind` icon rather than the raw abbreviations, matching
/// how `FitnessChartView`'s legend pairs the same icons with each series' name.
private struct DayMetricsPillRow: View {
    let metrics: FitnessMetrics
    /// Whether Form is an estimate: it follows the previous day's metrics, not this day's (MVP2-8).
    let isFormProjected: Bool
    /// Whether Load is an estimate although the day isn't projected: an activity was scored from
    /// perceived effort (MVP2-127). Fitness and Fatigue follow from Load, but only Load is marked.
    let isLoadEstimated: Bool
    /// `true` on a day with no completed activities — Load/Fitness/Fatigue describe that day's
    /// training input, which has nothing to say on a day nothing happened, so only Form (TSB, a
    /// trend that moves whether or not the athlete trained that day) is worth showing.
    let showsOnlyForm: Bool
    /// Called with the tapped pill's metric (MVP1-45).
    let onSelectMetric: (TrainingMetricKind) -> Void

    /// Extra spacing between Load and Fitness, on top of ``metricSpacing`` — Load is that day's
    /// raw load, a different kind of number from the three smoothed CTL/ATL/TSB series that
    /// follow it, so the wider gap reads as "one metric, then a separate group of three" rather
    /// than four equally-related values.
    private static let loadGroupSpacing: CGFloat = 24
    private static let metricSpacing: CGFloat = 15

    /// Load/CTL/ATL are unsigned — no sign shown. TSB is a balance that reads meaningfully as
    /// positive ("fresh") or negative ("fatigued"), so it always shows its sign.
    private static let unsignedFormat = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0))
    private static let signedFormat = FloatingPointFormatStyle<Double>.number
        .sign(strategy: .always()).precision(.fractionLength(0))

    var body: some View {
        HStack(spacing: 0) {
            if !showsOnlyForm {
                pill(.load, metrics.load, Self.unsignedFormat, isEstimated: metrics.isProjected || isLoadEstimated)
                Spacer().frame(width: Self.loadGroupSpacing)
                pill(.fitness, metrics.ctl, Self.unsignedFormat)
                Spacer().frame(width: Self.metricSpacing)
                pill(.fatigue, metrics.atl, Self.unsignedFormat)
                Spacer().frame(width: Self.metricSpacing)
            }
            pill(.form, metrics.tsb, Self.signedFormat, isEstimated: isFormProjected)
        }
    }

    private func pill(
        _ kind: TrainingMetricKind, _ value: Double, _ format: FloatingPointFormatStyle<Double>, isEstimated: Bool? = nil
    ) -> MetricPillView {
        // A projected day's figures come from planned workouts' estimated load rather than completed
        // activities (MVP2-8).
        MetricPillView(
            kind: kind, value: value.formatted(format), isEstimated: isEstimated ?? metrics.isProjected,
            onSelect: onSelectMetric
        )
    }
}

/// One metric's plain value followed by its icon pill, e.g. "42" then a "battery.100" pill — only
/// the icon sits in a pill (grey, matching `WeekdayPillView`'s own). The icon is plain `.primary`,
/// not tinted per metric — matching `FitnessChartView`'s legend (which pairs the same icon with
/// its series color) would need the value's own color scale threaded down here for no real gain,
/// since the icon shape alone already disambiguates Load/Fitness/Fatigue/Form at this size. The
/// value carries no pill/background at all, so it doesn't compete visually with the icon. Tapping
/// anywhere on the pill (MVP1-45) opens the fitness metrics detail view for just this metric.
private struct MetricPillView: View {
    let kind: TrainingMetricKind
    let value: String
    let isEstimated: Bool
    let onSelect: (TrainingMetricKind) -> Void

    var body: some View {
        Button {
            onSelect(kind)
        } label: {
            HStack(spacing: 4) {
                Text(value)
                    .foregroundStyle(.primary)
                Image(systemName: kind.icon)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background {
                        Capsule().fill(unhighlightedPillBackground)
                    }
            }
            .font(.system(size: 11, weight: .regular, design: .default))
            // Same reasoning as `WeekdayPillView`: the icon pill is a small fixed-size badge, capped
            // rather than unbounded, so it stays compact even at large accessibility text sizes.
            .dynamicTypeSize(.large)
        }
        // Plain, not the default button chrome (tint color, press-state dimming beyond what a
        // small pill needs) — this is a small inline value/icon, not a call-to-action button.
        .buttonStyle(.plain)
        // Without this, VoiceOver reads the icon's own SF Symbol name ("battery 100 percent")
        // instead of what it actually represents here — combining the two elements into one and
        // giving it an explicit label makes this read as "Fitness, 42" instead of two
        // disconnected fragments ("42", then "battery 100 percent").
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(kind.name), \(EstimateMarker.spoken(value, isEstimated: isEstimated))")
        .accessibilityHint("Opens an explanation of \(kind.name)")
    }
}
