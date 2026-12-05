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
/// started. Second line: duration and, when recorded, distance in large figures, then the Load (TRIMP) behind a
/// bolt icon, and the climb (if over 50m, marked with a mountain icon), indented to align with the name above.
struct ActivityCard: View {
    let activity: Activity
    /// Everything the card shows beyond the activity itself — TRIMP, overlap badge, intensity tint and
    /// the linked plan's expected values — from `MicroCycleViewModel.activityCardContent(for:)`.
    let content: MicroCycleViewModel.ActivityCardContent
    /// The athlete's time zone, in which the time of day is shown.
    let timeZone: TimeZone
    let onSelect: () -> Void

    /// The second line omits the load entirely when this is `nil` (couldn't be computed) or
    /// rounds to `0` (nothing worth showing).
    private var trainingLoad: Double? { content.trainingLoad }
    /// `nil` when the activity isn't part of any overlap worth flagging, in which case no badge shows.
    private var overlapWarning: OverlapRecommendation? { content.overlapWarning }
    /// The colour of the ``SportBadge`` (MVP2-51, IOS-101); `nil` draws it grey.
    private var intensity: IntensityAssessment? { content.intensity }
    /// The linked plan's expected values: its TRIMP follows the actual TRIMP after a slash, and its
    /// duration and distance sit in a tertiary colour directly below the actual ones.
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
                // One `Text`, so that on a narrow phone the whole line shrinks alike rather than one part of it.
                TimelineCardStyle.figureLine(extentText, details: [shownLoadText, climbText])
                    .lineLimit(1)
                    .minimumScaleFactor(TimelineCardStyle.figureScale)
                    // Shrinks only for want of width: short of height it would shrink a line that fits.
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(.secondary)
                    .padding(.leading, TimelineCardStyle.secondLineIndent)
                    .padding(.top, -TimelineCardStyle.secondLineLift)
                    // Spelled out: the figures and symbols alone don't say what they are.
                    .accessibilityLabel(figureLineAccessibilityLabel)
                if let plannedExtentText {
                    plannedExtentText
                        .font(TimelineCardStyle.figureFont)
                        .lineLimit(1)
                        .minimumScaleFactor(TimelineCardStyle.figureScale)
                        .padding(.leading, TimelineCardStyle.secondLineIndent)
                        .accessibilityLabel(plannedExtentAccessibilityLabel)
                }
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

    private static let partSpacing = TimelineCardStyle.partSpacing

    /// Hour and minute.
    private static func timeFormat(timeZone: TimeZone) -> Date.FormatStyle {
        var format = Date.FormatStyle.dateTime.hour().minute()
        format.timeZone = timeZone
        return format
    }

    private var durationString: String {
        TimelineCardStyle.durationText(activity.duration)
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

    /// "85 / 90": the actual TRIMP, then the expected one after a slash in a tertiary colour (a dash
    /// stands in for an actual that couldn't be scored). Each piece carries its own monospaced digits so
    /// the pair reads as one figure.
    private var loadText: Text {
        let format = TimelineCardStyle.loadFormat
        let actualString = actualLoad.map { $0.formatted(format) }
        let actual = Text(actualString ?? "–").monospacedDigit()
        guard let plannedLoad else { return actual }
        let plannedString = plannedLoad.formatted(format)
        // Interpolating styled `Text`s rather than `+`, which is deprecated on the iOS 26 SDK.
        let expected = Text(" / \(plannedString)").monospacedDigit().foregroundStyle(.tertiary)
        return Text("\(actual)\(expected)")
    }

    /// The load behind a bolt icon, or `nil` with neither an actual nor a planned one.
    private var shownLoadText: Text? {
        // Rounds first, then checks that against zero (``actualLoad``) — `loadFormat` itself rounds to the nearest
        // whole number, so a raw value like 0.3 is `> 0` but would still display as "0".
        guard actualLoad != nil || plannedLoad != nil else { return nil }
        return Text("\(Image(systemName: TrainingMetricKind.load.icon)) \(loadText)")
    }

    private var figureLineAccessibilityLabel: String {
        guard actualLoad != nil || plannedLoad != nil else { return secondLineAccessibilityLabel }
        return secondLineAccessibilityLabel + ", " + loadAccessibilityLabel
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

    /// The linked plan's expected duration and distance — both, whichever the workout is defined by (the
    /// other is projected from the athlete's pace) — in the same "duration   distance" layout as
    /// `extentText`, so each lands under the actual value it compares with. Monospaced digits keep a
    /// duration's width equal to the actual duration's.
    private var plannedExtentText: Text? {
        let duration = planned?.duration.map {
            Text(TimelineCardStyle.durationText($0))
        }
        let distance = planned?.distanceMeters.map {
            Text(TimelineCardStyle.distanceText(meters: $0))
        }
        switch (duration, distance) {
        case (let duration?, let distance?):
            return Text("\(duration)\(Self.partSpacing)\(distance)").foregroundStyle(.tertiary)
        case (let duration?, nil):
            return duration.foregroundStyle(.tertiary)
        case (nil, let distance?):
            return distance.foregroundStyle(.tertiary)
        case (nil, nil):
            return nil
        }
    }

    private var secondLineAccessibilityLabel: String {
        var parts = [TimelineCardStyle.spokenDuration(activity.duration)]
        if let distanceMeters = activity.distanceMeters {
            parts.append(TimelineCardStyle.spokenDistance(meters: distanceMeters))
        }
        if let gainMeters = activity.elevation?.gainMeters, gainMeters > 50 {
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

    /// "1:30:00   8 km" — duration always shown as H:MM:SS, the distance left out entirely (not shown as "0 km")
    /// when the source doesn't report one.
    private var extentText: Text {
        let distance = activity.distanceMeters.map { TimelineCardStyle.distanceText(meters: $0) }
        return TimelineCardStyle.extentText(duration: durationString, distance: distance, isColored: true)
            ?? Text(durationString)
    }

    /// The climb behind a mountain icon, when it is more than 50 m.
    private var climbText: Text? {
        guard let gainMeters = activity.elevation?.gainMeters, gainMeters > 50 else { return nil }
        return Text("\(Image(systemName: "mountain.2")) \(TimelineCardStyle.distanceText(meters: gainMeters))")
    }
}
