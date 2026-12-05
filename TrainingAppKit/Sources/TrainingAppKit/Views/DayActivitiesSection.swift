import SwiftUI
import TrainingCore

/// The week view's own background, a grey distinct from the cards on it, which read as raised. Not `private`:
/// `MicroCycleView` sets it as the day list's background, and a missed workout's card takes it.
#if os(iOS)
let microCycleViewBackground = Color(.systemGroupedBackground)
#else
// This view only ever ships on iOS; the fallback exists purely so TrainingAppKit (built for both
// iOS and macOS, per Package.swift) still compiles on macOS, e.g. for host-side tooling/tests.
let microCycleViewBackground = Color(white: 0.93)
#endif

/// Renders one day in the week view's day list (design doc §2.1, MVP1-39/MVP1-40/MVP1-41): a section header with
/// the day's name, its Load, Fitness, Fatigue and Form below that, and then the day's races, completed activities and
/// planned workouts as cards across the full width.
///
/// Every day in the displayed week gets a section, whether or not it has activities: a day with nothing shows its
/// header and metrics alone, with no "rest day" text.
///
/// Deliberately holds no local `@State`: `MicroCycleView` recreates the scroll view a given week's rows
/// live in (via `.id(...)` on that week's first date) whenever the displayed week changes, so a
/// swipe resets scroll position instead of leaking it into the next week — any local state added
/// here (an expand/collapse toggle, say) would be silently reset by the same mechanism. If this
/// type ever needs its own state, that interaction needs accounting for first.
struct DayActivitiesSection: View {
    let date: Date
    /// Whether `date` is today, in the athlete's calendar — highlights the day's header.
    let isToday: Bool
    /// This day's Load/CTL/ATL/TSB, shown under the day's name (MVP1-40) — `nil` before
    /// the first load, in which case no row renders (rather than a row of placeholder zeros).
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
    /// Called when one of this day's Load/Fitness/Fatigue/Form values is tapped (MVP1-45) —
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
            HStack(alignment: .dayDateCenter, spacing: 12) {
                DayHeaderTitle(date: date, isToday: isToday, timeZone: timeZone)
                Button(action: onAddEntry) {
                    Image(systemName: "plus.circle")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                        // A larger target than the small symbol, without taking more room in the header.
                        .padding(10)
                        .contentShape(Rectangle())
                        .padding(-10)
                }
                .buttonStyle(.plain)
                .disabled(!canAddWorkout)
                .opacity(canAddWorkout ? 1 : 0.35)
                .accessibilityLabel("Add")
            }
            if let metrics {
                DayMetricsRow(
                    metrics: metrics, isFormProjected: isFormProjected, isLoadEstimated: isLoadEstimated,
                    onSelectMetric: onSelectMetric
                )
            }

            ForEach(races) { race in
                RaceCard(race: race)
            }

            ForEach(activities) { activity in
                ActivityCard(
                    activity: activity,
                    content: activityCard(activity),
                    timeZone: timeZone,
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

extension VerticalAlignment {
    private enum DayDateCenter: AlignmentID {
        static func defaultValue(in context: ViewDimensions) -> CGFloat { context[VerticalAlignment.center] }
    }

    /// The middle of a day header's date, which stands on the day name's baseline and so lower than the middle of
    /// the header.
    static let dayDateCenter = VerticalAlignment(DayDateCenter.self)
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
                .font(.title3.bold())
                .foregroundStyle(isToday ? Color.accentColor : Color.primary)
            Spacer()
            Text(Self.dateText(date, timeZone: timeZone))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                // What stands beside the header is centred on the date.
                .alignmentGuide(.dayDateCenter) { $0[VerticalAlignment.center] }
        }
        .lineLimit(1)
        // One header: "Friday, 4 December".
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        // The colour alone would not say it.
        .accessibilityValue(isToday ? "Today" : "")
    }
}

/// Load, Fitness, Fatigue and Form (TRIMP/CTL/ATL/TSB) under a day's name (design doc §2.1, MVP1-40, IOS-101),
/// each its name above its value. They spread over the whole width with equal gaps, Load against the leading edge and
/// Form against the trailing one. Each is as wide as the longest name, so a metric stands in the same place on every
/// day, whatever its value.
private struct DayMetricsRow: View {
    let metrics: FitnessMetrics
    /// Whether Form is an estimate: it follows the previous day's metrics, not this day's (MVP2-8).
    let isFormProjected: Bool
    /// Whether Load is an estimate although the day isn't projected: an activity was scored from
    /// perceived effort (MVP2-127). Fitness and Fatigue follow from Load, but only Load is marked.
    let isLoadEstimated: Bool
    /// Called with the tapped value's metric (MVP1-45).
    let onSelectMetric: (TrainingMetricKind) -> Void

    /// Load/CTL/ATL are unsigned — no sign shown. TSB is a balance that reads meaningfully as
    /// positive ("fresh") or negative ("fatigued"), so it always shows its sign.
    private static let unsignedFormat = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0))
    private static let signedFormat = FloatingPointFormatStyle<Double>.number
        .sign(strategy: .always()).precision(.fractionLength(0))

    var body: some View {
        // All four beside each other; two by two when large text leaves no room for that.
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top, spacing: 0) {
                load(.leading)
                Spacer(minLength: Self.minimumGap)
                fitness(.center)
                Spacer(minLength: Self.minimumGap)
                fatigue(.center)
                Spacer(minLength: Self.minimumGap)
                form(.trailing)
            }
            VStack(spacing: Self.minimumGap) {
                HStack(alignment: .top, spacing: 0) {
                    load(.leading)
                    Spacer(minLength: Self.minimumGap)
                    fitness(.trailing)
                }
                HStack(alignment: .top, spacing: 0) {
                    fatigue(.leading)
                    Spacer(minLength: Self.minimumGap)
                    form(.trailing)
                }
            }
        }
    }

    private func load(_ alignment: HorizontalAlignment) -> some View {
        column(.load, metrics.load, Self.unsignedFormat, alignment, isEstimated: metrics.isProjected || isLoadEstimated)
    }

    private func fitness(_ alignment: HorizontalAlignment) -> some View {
        column(.fitness, metrics.ctl, Self.unsignedFormat, alignment)
    }

    private func fatigue(_ alignment: HorizontalAlignment) -> some View {
        column(.fatigue, metrics.atl, Self.unsignedFormat, alignment)
    }

    private func form(_ alignment: HorizontalAlignment) -> some View {
        column(.form, metrics.tsb, Self.signedFormat, alignment, isEstimated: isFormProjected)
    }

    /// The least room between two metrics, on a narrow phone or at large text sizes.
    private static let minimumGap: CGFloat = 8

    private func column(
        _ kind: TrainingMetricKind, _ value: Double, _ format: FloatingPointFormatStyle<Double>,
        _ alignment: HorizontalAlignment, isEstimated: Bool? = nil
    ) -> some View {
        // A projected day's figures come from planned workouts' estimated load rather than completed
        // activities (MVP2-8).
        DayMetricView(
            kind: kind, value: value.formatted(format), isEstimated: isEstimated ?? metrics.isProjected,
            alignment: alignment, onSelect: onSelectMetric
        )
    }
}

/// One metric's name above its value. Tapping it (MVP1-45) opens the fitness metrics detail view for just this
/// metric.
private struct DayMetricView: View {
    let kind: TrainingMetricKind
    let value: String
    let isEstimated: Bool
    /// How the name and value stand over each other: as their column does.
    let alignment: HorizontalAlignment
    let onSelect: (TrainingMetricKind) -> Void

    var body: some View {
        Button {
            onSelect(kind)
        } label: {
            VStack(alignment: alignment, spacing: 1) {
                Text(kind.name)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(value)
                    .font(.subheadline.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.primary)
                // No height, only width: every metric takes that of the longest name.
                ZStack {
                    ForEach(TrainingMetricKind.allCases, id: \.self) { Text($0.name) }
                }
                .font(.caption)
                .frame(height: 0)
                .hidden()
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            // Shrinks only for want of width: short of height it would shrink a value that fits.
            .fixedSize(horizontal: false, vertical: true)
            .contentShape(Rectangle())
        }
        // Plain, not the default button chrome: an inline value, not a call-to-action button.
        .buttonStyle(.plain)
        // One element: "Fitness, 42".
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(kind.name), \(EstimateMarker.spoken(value, isEstimated: isEstimated))")
        .accessibilityHint("Opens an explanation of \(kind.name)")
    }
}
