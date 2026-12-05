import SwiftUI
import TrainingCore

/// VoiceOver/tooltip text for `ActivityCard`'s overlap-warning badge (MVP1-63) — mirrors what
/// `ActivityOverlapChecker`'s own doc comments say to do about each case, condensed to a phrase
/// short enough to read as one badge's label rather than a full sentence.
extension OverlapRecommendation {
    var warningLabel: String {
        switch self {
        case .duplicate: "Possible duplicate activity"
        case .merge: "Overlaps another activity with different data"
        case .conflict: "Overlaps another activity"
        case .join: "May be one session split in two"
        case .possibleMultisport: "Close to another activity"
        }
    }
}

/// A completed activity, rendered as a filled card under its day's header (design
/// doc §2.1, MVP1-41) rather than a plain list row — tapping it presents `ActivityDetailView` in a
/// sheet (see `MicroCycleView`'s `.sheet(item: $selectedActivity)`), so this is a plain `Button` rather
/// than a `NavigationLink(value:)`/`navigationDestination` push.
///
/// Headline line: the ``SportBadge`` (sport and intensity), the name, and at the trailing end the time of day it
/// started. Below, under the name (or under the badge when they need the room), the ``WorkoutFigures``: duration,
/// distance when recorded, the climb (if over 50m) and the Load (TRIMP), with a linked plan's expected values
/// under them.
struct ActivityCard: View {
    let activity: Activity
    /// Everything the card shows beyond the activity itself — TRIMP, overlap badge, intensity tint and
    /// the linked plan's expected values — from `MicroCycleViewModel.activityCardContent(for:)`.
    let content: MicroCycleViewModel.ActivityCardContent
    /// The athlete's time zone, in which the time of day is shown.
    let timeZone: TimeZone
    let onSelect: () -> Void

    /// The card omits the load entirely when this is `nil` (couldn't be computed) or rounds to `0` (nothing
    /// worth showing).
    private var trainingLoad: Double? { content.trainingLoad }
    /// `nil` when the activity isn't part of any overlap worth flagging, in which case no badge shows.
    private var overlapWarning: OverlapRecommendation? { content.overlapWarning }
    /// The colour of the ``SportBadge`` (MVP2-51, IOS-101); `nil` draws it grey.
    private var intensity: IntensityAssessment? { content.intensity }
    /// The linked plan's expected values, shown in a tertiary colour directly below the actual ones.
    private var planned: MicroCycleViewModel.LinkedPlanExpectation? { content.planned }

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: TimelineCardStyle.iconSpacing) {
                    SportBadge(symbolName: activity.sport.symbolName(venue: activity.venue), kind: .done, tint: intensity?.tint)
                    Text(content.title)
                        .bold()
                        .foregroundStyle(.primary)
                    if let overlapWarning {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                            .accessibilityLabel(overlapWarning.warningLabel)
                    }
                    Spacer()
                    Text(activity.start, format: Self.timeFormat(timeZone: timeZone))
                        .font(TimelineCardStyle.detailFont.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .font(TimelineCardStyle.titleFont)
                WorkoutFigures(figures: figures, planned: plannedFigures)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Spelled out: the figures and symbols alone don't say what they are.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(figuresAccessibilityLabel)
            }
            .cardStyle(.filled)
        }
        .buttonStyle(.plain)
        // The badge's colour is visual only; say what it means.
        // The sport's symbol is decorative, so a plan's name as the title (e.g. "Tempo") needs the sport
        // said too (MVP2-152).
        .accessibilityValue(
            [content.title == activity.sport.displayName && activity.venue == nil
                ? nil : activity.sport.displayName(venue: activity.venue),
             intensity?.accessibilityDescription]
                .compactMap { $0 }.joined(separator: ", ")
        )
    }

    /// Hour and minute.
    private static func timeFormat(timeZone: TimeZone) -> Date.FormatStyle {
        var format = Date.FormatStyle.dateTime.hour().minute()
        format.timeZone = timeZone
        return format
    }

    /// The actual TRIMP, or `nil` when it couldn't be scored or rounds to nothing — the same rule as
    /// the planned one.
    private var actualLoad: Double? {
        guard let trainingLoad, trainingLoad.rounded() > 0 else { return nil }
        return trainingLoad
    }

    /// The linked plan's expected TRIMP, under the same rounds-to-nothing rule.
    private var plannedLoad: Double? {
        guard let load = planned?.load, load.rounded() > 0 else { return nil }
        return load
    }

    /// The actual values. With a planned load but no actual one, a dash stands in for the actual.
    private var figures: WorkoutFigures.Row {
        .init(
            duration: TimelineCardStyle.durationText(activity.duration),
            distance: activity.distanceMeters.map { TimelineCardStyle.distanceText(meters: $0) },
            climb: shownClimbMeters.map { TimelineCardStyle.distanceText(meters: $0) },
            // Rounds first, then checks that against zero (``actualLoad``): the format rounds to the nearest whole
            // number, so a raw value like 0.3 is `> 0` but would still display as "0".
            load: actualLoad.map { $0.formatted(TimelineCardStyle.loadFormat) } ?? (plannedLoad == nil ? nil : "–")
        )
    }

    /// The linked plan's expected values: duration and distance, whichever the workout is defined by (the other
    /// is projected from the athlete's pace), and the load.
    private var plannedFigures: WorkoutFigures.Row? {
        guard let planned else { return nil }
        return .init(
            duration: planned.duration.map { TimelineCardStyle.durationText($0) },
            distance: planned.distanceMeters.map { TimelineCardStyle.distanceText(meters: $0) },
            load: plannedLoad.map { $0.formatted(TimelineCardStyle.loadFormat) }
        )
    }

    /// The climb, when it is significant: more than 50 m.
    private var shownClimbMeters: Double? {
        guard let gainMeters = activity.elevation?.gainMeters, gainMeters > 50 else { return nil }
        return gainMeters
    }

    private var figuresAccessibilityLabel: String {
        var label = extentAccessibilityLabel
        if actualLoad != nil || plannedLoad != nil { label += ", " + loadAccessibilityLabel }
        if planned?.duration != nil || planned?.distanceMeters != nil { label += ". " + plannedExtentAccessibilityLabel }
        return label
    }

    private var loadAccessibilityLabel: String {
        let format = TimelineCardStyle.loadFormat
        var label = actualLoad.map {
            "Load " + EstimateMarker.spoken($0.formatted(format), isEstimated: content.isTrainingLoadEstimated)
        } ?? "Load not scored"
        if let plannedLoad {
            label += ", planned " + EstimateMarker.spoken(plannedLoad.formatted(format), isEstimated: planned?.isLoadEstimated ?? false)
        }
        return label
    }

    private var extentAccessibilityLabel: String {
        var parts = [TimelineCardStyle.spokenDuration(activity.duration)]
        if let distanceMeters = activity.distanceMeters {
            parts.append(TimelineCardStyle.spokenDistance(meters: distanceMeters))
        }
        if let gainMeters = shownClimbMeters {
            parts.append("climb " + TimelineCardStyle.spokenDistance(meters: gainMeters))
        }
        return parts.joined(separator: ", ")
    }

    private var plannedExtentAccessibilityLabel: String {
        var parts: [String] = []
        if let duration = planned?.duration {
            let spoken = TimelineCardStyle.spokenDuration(duration)
            parts.append("duration " + EstimateMarker.spoken(spoken, isEstimated: planned?.isDurationEstimated ?? false))
        }
        if let distance = planned?.distanceMeters {
            let spoken = TimelineCardStyle.spokenDistance(meters: distance)
            parts.append("distance " + EstimateMarker.spoken(spoken, isEstimated: planned?.isDistanceEstimated ?? false))
        }
        return "Planned " + parts.joined(separator: ", ")
    }
}
