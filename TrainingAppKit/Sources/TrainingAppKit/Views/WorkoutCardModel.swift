import Foundation
import TrainingCore

/// What a ``WorkoutCard`` shows and says (IOS-105): one description for a completed activity, a planned workout and a
/// missed one, so the three differ only where their content does.
struct WorkoutCardModel: Equatable {
    /// Done, still planned, or missed: the badge's shape and the card's surface.
    let kind: SportBadge.Kind
    let title: String
    let symbolName: String
    /// The colour of the ``SportBadge``; `nil` draws it grey.
    let intensity: IntensityAssessment?
    /// A done workout's time of day, at the trailing end of the name. `nil` on a planned or missed one, which its
    /// card and badge set apart.
    let timeOfDay: String?
    let figures: WorkoutFigures.Row
    /// What a done workout's linked plan expected, shown under ``figures``.
    let plannedFigures: WorkoutFigures.Row?
    /// A done activity's overlap issue (MVP1-63), a warning sign beside the name.
    let overlapWarning: OverlapRecommendation?
    /// Whether the Watch sync sent this plan to the Apple Watch (MVP2-119).
    let isOnWatch: Bool
    /// Why this plan's workout can't go on the Apple Watch (MVP2-119).
    let watchProblem: String?
    /// A run's intensity over its time, drawn behind the card (IOS-106); `nil` for none.
    let profile: IntensityProfile?
    /// The card is one element to VoiceOver. These say what its looks do: the figures' meaning, which are estimates,
    /// and whether it was done.
    let accessibilityLabel: String
    let accessibilityValue: String
    let accessibilityHint: String

    /// Whether a row stands under the name: figures, or the Watch mark alone.
    var hasFiguresRow: Bool { !figures.isEmpty || isOnWatch }

    /// Whether anything stands under the name for the badge to reach down beside: the figures' row or the reason the
    /// workout can't go on the Watch. Without, the badge sets the height of the card.
    var hasContentUnderName: Bool { hasFiguresRow || watchProblem != nil }

    var cardKind: CardStyle.Kind {
        switch kind {
        case .done: .filled
        case .planned: .planned
        case .missed: .missed
        }
    }

    /// The card of a completed activity: its time of day, and the linked plan's expected values under its own.
    ///
    /// - Parameters:
    ///   - activity: The completed activity.
    ///   - content: What the card shows beyond it, from `MicroCycleViewModel.activityCardContent(for:)`.
    ///   - timeZone: The athlete's time zone, in which the time of day is shown.
    ///   - locale: How the time of day is written.
    static func done(
        _ activity: Activity, content: MicroCycleViewModel.ActivityCardContent, timeZone: TimeZone,
        locale: Locale = .current
    ) -> Self {
        let time = timeText(activity.start, timeZone: timeZone, locale: locale)
        let planned = content.planned
        // The sport's symbol is decorative, so a plan's name as the title (e.g. "Tempo") needs the sport said too
        // (MVP2-152). The badge's colour is visual only; say what it means.
        let sport = content.title == activity.sport.displayName && activity.venue == nil
            ? nil : activity.sport.displayName(venue: activity.venue)
        return Self(
            kind: .done,
            title: content.title,
            symbolName: activity.sport.symbolName(venue: activity.venue),
            intensity: content.intensity,
            timeOfDay: time,
            figures: .completed(activity, load: content.trainingLoad, planned: planned),
            plannedFigures: planned.map(WorkoutFigures.Row.expected),
            overlapWarning: content.overlapWarning,
            isOnWatch: false,
            watchProblem: nil,
            profile: content.profile,
            accessibilityLabel: [
                content.title, content.overlapWarning?.warningLabel, time, spokenFigures(activity, content)
            ].compactMap { $0 }.joined(separator: ", "),
            accessibilityValue: [
                sport, content.intensity?.accessibilityDescription, content.profile?.spokenSpread(locale: locale)
            ].compactMap { $0 }.joined(separator: ", "),
            accessibilityHint: "Shows the activity's details"
        )
    }

    /// The card of a plan without a completed activity, still to do or missed.
    ///
    /// - Parameters:
    ///   - content: What the card shows, from `MicroCycleViewModel.plannedCardContent(for:asOf:)`.
    ///   - locale: How the profile's percentages are written.
    static func planned(_ content: MicroCycleViewModel.PlannedCardContent, locale: Locale = .current) -> Self {
        let summary = content.summary
        let isMissed = content.isMissed
        var watchProblem: String?
        if case .unsupported(let reason) = content.watchStatus { watchProblem = reason }
        return Self(
            kind: isMissed ? .missed : .planned,
            title: summary.name ?? "Planned workout",
            symbolName: summary.sport.symbolName(venue: summary.venue),
            // A missed workout's badge is grey whatever its intensity (``SportBadge``).
            intensity: content.intensity,
            timeOfDay: nil,
            figures: .upcoming(summary, isMissed: isMissed),
            plannedFigures: nil,
            overlapWarning: nil,
            isOnWatch: content.watchStatus == .onWatch,
            watchProblem: watchProblem,
            profile: content.profile,
            accessibilityLabel: spokenPlan(content),
            accessibilityValue: content.profile?.spokenSpread(locale: locale) ?? "",
            accessibilityHint: "Shows the workout's details"
        )
    }

    /// Hour and minute.
    static func timeText(_ date: Date, timeZone: TimeZone, locale: Locale = .current) -> String {
        var format = Date.FormatStyle.dateTime.hour().minute().locale(locale)
        format.timeZone = timeZone
        return date.formatted(format)
    }

    /// A completed activity's figures in words: duration, distance, climb and load, then what was planned.
    private static func spokenFigures(
        _ activity: Activity, _ content: MicroCycleViewModel.ActivityCardContent
    ) -> String {
        var parts = [WorkoutCardStyle.spokenDuration(activity.duration)]
        if let distanceMeters = activity.distanceMeters {
            parts.append(WorkoutCardStyle.spokenDistance(meters: distanceMeters))
        }
        if let gainMeters = activity.significantClimbMeters {
            parts.append("climb " + WorkoutCardStyle.spokenAscent(meters: gainMeters))
        }
        let planned = content.planned
        let load = WorkoutFigures.Row.shownLoad(content.trainingLoad)
        let plannedLoad = WorkoutFigures.Row.shownLoad(planned?.load)
        if load != nil || plannedLoad != nil {
            parts.append(load.map {
                "Load " + EstimateMarker.spoken(
                    $0.formatted(WorkoutCardStyle.loadFormat), isEstimated: content.isTrainingLoadEstimated
                )
            } ?? "Load not scored")
            if let plannedLoad {
                parts.append("planned " + EstimateMarker.spoken(
                    plannedLoad.formatted(WorkoutCardStyle.loadFormat), isEstimated: planned?.isLoadEstimated ?? false
                ))
            }
        }
        var label = parts.joined(separator: ", ")

        var plannedParts: [String] = []
        if let duration = planned?.duration {
            let spoken = WorkoutCardStyle.spokenDuration(duration)
            plannedParts.append(
                "duration " + EstimateMarker.spoken(spoken, isEstimated: planned?.isDurationEstimated ?? false)
            )
        }
        if let distance = planned?.distanceMeters {
            let spoken = WorkoutCardStyle.spokenDistance(meters: distance)
            plannedParts.append(
                "distance " + EstimateMarker.spoken(spoken, isEstimated: planned?.isDistanceEstimated ?? false)
            )
        }
        if !plannedParts.isEmpty { label += ". Planned " + plannedParts.joined(separator: ", ") }
        return label
    }

    /// A planned or missed workout in words.
    private static func spokenPlan(_ content: MicroCycleViewModel.PlannedCardContent) -> String {
        let summary = content.summary
        let isMissed = content.isMissed
        var parts = ["\(isMissed ? "Missed" : "Planned"): \(summary.name ?? "Planned workout")"]
        // As on a done card: the sport's symbol is decorative, so a name that isn't the sport's leaves it to be said.
        // Without a name the workout is gone, and its sport with it.
        if let name = summary.name, name != summary.sport.displayName || summary.venue != nil {
            parts.append(summary.sport.displayName(venue: summary.venue))
        }
        if !isMissed, let load = WorkoutFigures.Row.shownLoad(summary.load) {
            let spoken = load.formatted(WorkoutCardStyle.loadFormat)
            parts.append("load " + EstimateMarker.spoken(spoken, isEstimated: summary.isLoadEstimated))
        }
        if let duration = summary.duration {
            let spoken = WorkoutCardStyle.spokenDuration(duration)
            parts.append(EstimateMarker.spoken(spoken, isEstimated: summary.isDurationEstimated))
        }
        if let distance = summary.distanceMeters {
            let spoken = WorkoutCardStyle.spokenDistance(meters: distance)
            parts.append(EstimateMarker.spoken(spoken, isEstimated: summary.isDistanceEstimated))
        }
        if let intensity = content.intensity, !isMissed {
            parts.append(intensity.category.displayName.lowercased() + " intensity")
        }
        parts.append(isMissed ? "not done" : "not yet done")
        switch content.watchStatus {
        case .onWatch:
            parts.append("on Apple Watch")
        case .unsupported(let reason):
            parts.append("can't go on Apple Watch: \(reason)")
        case nil:
            break
        }
        return parts.joined(separator: ", ")
    }
}
