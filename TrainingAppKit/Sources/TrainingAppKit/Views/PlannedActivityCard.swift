import SwiftUI
import TrainingCore

/// A planned activity that hasn't been reconciled to a completed one yet (MVP2-37) — same layout
/// and silhouette as `ActivityCard` (sport icon, name, expected load, then duration and distance), on
/// the planned surface inside a dashed outline (``CardStyle``, IOS-101), with its intensity marker an
/// unfilled "circle.circle" (MVP2-51) instead of `ActivityCard`'s solid filled circle, so it reads as
/// "not done yet" at a glance (design doc §2.1). One already matched to a completed activity
/// (`completedActivityID != nil`) is skipped: the completed activity's own card above already
/// represents it.
///
/// On a day that has already passed (`isMissed`), a plan still without a completed activity was
/// missed, and the card is drawn differently: the plain view background with a thin solid outline,
/// secondary text, no expected load, and no intensity marker — what was planned but didn't happen,
/// not something still to do.
///
/// A plan the Watch sync sent to the Apple Watch shows a small Watch symbol at the trailing end of
/// the second row, under the expected load, and one
/// whose workout can't go on the Watch shows a warning line with the reason (MVP2-119,
/// `PlannedCardContent.watchStatus`). Neither shows on a missed plan or while sending is off.
///
/// Tapping it (MVP2-38) presents the planned-workout detail sheet — see `MicroCycleView`'s
/// `.sheet(item: $selectedPlan)`. A value the workout sets (a target duration or distance, a load
/// the athlete typed in) and an estimate (the estimator's load, a duration or distance forecast from
/// the athlete's paces) are written alike; VoiceOver says which is estimated (MVP2-8). Both duration and
/// distance are shown, as on `ActivityCard`, whichever the workout is defined by.
struct PlannedActivityCard: View {
    let plan: PlannedActivity
    /// The card's summary, intensity and missed state, from `MicroCycleViewModel.plannedCardContent(for:)`.
    let content: MicroCycleViewModel.PlannedCardContent
    let onSelect: () -> Void

    private var summary: MicroCycleViewModel.PlannedCardSummary { content.summary }
    /// The workout's intended intensity (MVP2-43), shown as a small coloured ring leading the
    /// headline row — the counterpart of `ActivityCard`'s own filled-circle marker; `nil` leaves
    /// that slot empty.
    private var intensity: IntensityAssessment? { content.intensity }
    /// Whether this plan's day has passed without a completed activity matching it — drawn as an
    /// outlined card on the plain view background, with secondary text and no expected load: what
    /// was planned but didn't happen, not something still to do. Ignores `intensity`.
    private var isMissed: Bool { content.isMissed }
    /// Whether the Watch sync sent this plan to the Apple Watch (MVP2-119): a Watch symbol at the
    /// trailing end of the second row.
    private var isOnWatch: Bool { content.watchStatus == .onWatch }

    var body: some View {
        if plan.completedActivityID == nil {
            Button(action: onSelect) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: TimelineCardStyle.iconSpacing) {
                        // Reserves `intensityMarkerWidth` whether or not `intensity` is set (and
                        // never on a missed plan), so the sport icon lands at the same x as on
                        // `ActivityCard` and on a plan with no intensity yet, and the second line starts
                        // under the name. A `ZStack`, not a `Group`: an empty group takes no frame.
                        ZStack {
                            if let intensity, !isMissed {
                                Image(systemName: "circle.circle")
                                    .foregroundStyle(intensity.tint)
                                    // Decorative — `accessibilityLabel` below already spells out the
                                    // intensity; without this, the symbol's own default label would
                                    // add a redundant "circle, circle" ahead of it.
                                    .accessibilityHidden(true)
                            }
                        }
                        .frame(width: TimelineCardStyle.intensityMarkerWidth)
                        Image(systemName: summary.sport.symbolName(venue: summary.venue))
                            .foregroundStyle(isMissed ? .secondary : .primary)
                            .frame(width: TimelineCardStyle.iconWidth)
                        Text(summary.name ?? "Planned workout")
                            .bold()
                            .foregroundStyle(isMissed ? .secondary : .primary)
                        Spacer()
                        // No expected load on a missed workout: it never became training load.
                        if !isMissed, let load = summary.load, load.rounded() > 0 {
                            HStack(spacing: 2) {
                                Image(systemName: TrainingMetricKind.load.icon)
                                Text(load.formatted(TimelineCardStyle.loadFormat))
                            }
                            .foregroundStyle(.secondary)
                        }
                    }
                    .font(.subheadline)
                    // The duration and distance, with the Watch mark at the trailing end, under the
                    // expected load.
                    if extentText != nil || isOnWatch {
                        HStack {
                            extentText
                            Spacer()
                            if isOnWatch {
                                // Spoken in `accessibilityLabel` below.
                                Image(systemName: "applewatch")
                                    .accessibilityHidden(true)
                            }
                        }
                        // Monospaced digits, like `ActivityCard`'s second line.
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.leading, TimelineCardStyle.secondLineIndent)
                    }
                    if case .unsupported(let reason) = content.watchStatus {
                        // Orange only on the symbol: the reason is read as ordinary secondary text.
                        Label {
                            Text(reason)
                                .foregroundStyle(.secondary)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                        }
                        .font(.caption)
                        .padding(.leading, TimelineCardStyle.secondLineIndent)
                    }
                }
                .cardStyle(isMissed ? .missed : .planned)
            }
            .buttonStyle(.plain)
            // One element with the "planned" state spelled out — the marker is visual only.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel)
            .accessibilityHint("Shows the workout's details")
            .accessibilityAddTraits(.isButton)
        }
    }

    /// "45:00   8.2 km": the expected duration and distance in `ActivityCard`'s second-line layout. The
    /// distance is left out when it can't be forecast.
    private var extentText: Text? {
        TimelineCardStyle.extentText(
            duration: summary.duration.map { TimelineCardStyle.durationText($0) },
            distance: summary.distanceMeters.map { TimelineCardStyle.distanceText(meters: $0) },
            isColored: !isMissed
        )
    }

    private var accessibilityLabel: String {
        var parts = ["\(isMissed ? "Missed" : "Planned"): \(summary.name ?? "Planned workout")"]
        if let venue = summary.venue { parts.append(summary.sport.displayName(venue: venue)) }
        if !isMissed, let load = summary.load, load.rounded() > 0 {
            parts.append("load " + EstimateMarker.spoken(load.formatted(TimelineCardStyle.loadFormat), isEstimated: summary.isLoadEstimated))
        }
        if let duration = summary.duration {
            parts.append(EstimateMarker.spoken(TimelineCardStyle.spokenDuration(duration), isEstimated: summary.isDurationEstimated))
        }
        if let distance = summary.distanceMeters {
            parts.append(EstimateMarker.spoken(TimelineCardStyle.spokenDistance(meters: distance), isEstimated: summary.isDistanceEstimated))
        }
        if let intensity, !isMissed {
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
