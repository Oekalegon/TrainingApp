import SwiftUI
import TrainingCore

/// The climbs and then the descents, each hardest first: how long each was, what it gained or dropped, how steep it
/// was and the pace or speed it was run at.
struct ActivityClimbsTable: View {
    let climbs: [ActivityClimb]
    let descents: [ActivityClimb]
    let system: DistanceSystem
    /// How the sport's pace or speed is written; `nil` for a sport with neither, which shows the time instead.
    let measure: ActivityPaceMeasure?
    /// Whether the last column shows the pace, speed or time; a course, not yet run, has none (IOS-157).
    var showsEffort = true
    /// The row highlighted on the chart above, counting through the climbs and then the descents.
    @Binding var highlighted: Int?

    var body: some View {
        ActivityTableSizing { table }
    }

    private var table: some View {
        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 6) {
            if !climbs.isEmpty { rows(climbs, title: "Climb", height: "Ascent", from: 0) }
            if !descents.isEmpty {
                // Room between the two groups.
                if !climbs.isEmpty { Color.clear.frame(height: 6).gridCellUnsizedAxes(.horizontal) }
                rows(descents, title: "Downhill", height: "Descent", from: climbs.count)
            }
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A header row and a row for each of `items`, which are the rows from `first` on.
    @ViewBuilder
    private func rows(_ items: [ActivityClimb], title: String, height: String, from first: Int) -> some View {
        GridRow {
            Text(title).gridColumnAlignment(.leading)
            Text("Distance")
            Text(height)
            Text("Grade")
            if showsEffort { Text(measure.map { $0.style == .pace ? "Pace" : "Speed" } ?? "Time") }
        }
        .font(.caption).foregroundStyle(.secondary)
        ForEach(Array(items.enumerated()), id: \.offset) { index, climb in
            Divider()
            GridRow {
                // A modifier on a GridRow reaches every cell, so the row is read once, from its first cell.
                HStack(spacing: 8) {
                    Text("\(index + 1)").foregroundStyle(.secondary).fixedSize()
                    ActivityClimbShape(climb: climb, steepest: steepest)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(title) \(index + 1)")
                .accessibilityValue(spoken(climb))
                .highlightsStretchAccessibly(first + index, of: $highlighted)
                Group {
                    ActivityFigure.textWithSmallUnit(length(climb)).foregroundStyle(WorkoutColors.distance)
                    ActivityFigure.textWithSmallUnit(heightText(climb)).foregroundStyle(WorkoutColors.elevation)
                    Text(grade(climb)).foregroundStyle(ActivityGradeZone(grade: climb.grade).color ?? .primary)
                    if showsEffort {
                        ActivityFigure.textWithSmallUnit(effortText(climb)).foregroundStyle(measure == nil ? WorkoutColors.duration : .blue)
                    }
                }
                .accessibilityHidden(true)
            }
            .font(.subheadline).monospacedDigit()
            .highlightsStretch(first + index, of: $highlighted)
        }
    }

    /// The steepest grade listed, which the slopes of the small profiles are drawn against.
    private var steepest: Double { (climbs + descents).map { abs($0.grade) }.max() ?? 0 }

    private func start(_ climb: ActivityClimb) -> String {
        ActivityDistanceTrack.axisText(meters: climb.startMeters, in: system)
    }

    /// Whole metres, to tens, under a kilometre.
    private func length(_ climb: ActivityClimb) -> String {
        system == .metric && climb.lengthMeters < 1000
            ? "\(Int((climb.lengthMeters / 10).rounded()) * 10) m"
            : ActivityDistanceTrack.axisText(meters: climb.lengthMeters, in: system)
    }

    private func heightText(_ climb: ActivityClimb) -> String {
        ActivityDetailViewModel.heightText(climb.heightMeters, in: system)
    }

    private func grade(_ climb: ActivityClimb) -> String {
        climb.grade.formatted(.percent.precision(.fractionLength(1)))
    }

    /// The pace or speed over the climb, without its pauses.
    private func effortText(_ climb: ActivityClimb) -> String {
        guard let measure else { return WorkoutBlockCard.durationText(climb.seconds) }
        guard climb.seconds > 0, climb.lengthMeters > 0 else { return "–" }
        return measure.text(measure.value(secondsPerKilometer: climb.seconds / climb.lengthMeters * 1000))
    }

    private func spoken(_ climb: ActivityClimb) -> String {
        guard showsEffort else {
            return "at \(start(climb)), \(length(climb)) long, \(heightText(climb)) \(climb.isDescent ? "descended" : "gained"), \(grade(climb))"
        }
        return "at \(start(climb)), \(length(climb)) long, \(heightText(climb)) \(climb.isDescent ? "descended" : "gained"), \(grade(climb)), \(measure == nil ? "in" : "at") \(effortText(climb))"
    }
}
