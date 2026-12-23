import SwiftUI
import TrainingCore

/// The planned steps as a table under the activity screen's planned workout card (IOS-141), in the manner of ``ActivitySplitsTable``: a
/// row per step, repetitions expanded, with what the step asked for and the time, pace and average heart rate it got, under a
/// header row with a line between the rows. Time, pace and heart rate wear the colors the activity's details give them; what
/// was planned is secondary. The fourth column is a pace or a speed as the sport has it, and is left out for a sport with
/// neither.
struct ActivityIntervalsTable: View {
    let steps: [ActivityPlanComparison.StepRow]
    /// How the sport's pace or speed is written, or `nil` for a sport without one.
    let measure: ActivityPaceMeasure?
    /// The recorded steps that have a stretch on the chart above.
    var shownStepIDs: Set<Int> = []
    /// The row highlighted there.
    @Binding var highlighted: Int?

    var body: some View {
        // Its own height, never less: the stack drew the table shorter than the list had measured it, shrinking the step
        // names, which left a blank space above and below the card that grew with the number of steps (IOS-120).
        ActivityTableSizing { table }.fixedSize(horizontal: false, vertical: true)
    }

    private var table: some View {
        Grid(alignment: .trailing, horizontalSpacing: 8, verticalSpacing: 6) {
            GridRow {
                // No column asks for all the width: one that does squeezes the values into each other. The dividers make
                // the table as wide as its row.
                Text("Step").gridColumnAlignment(.leading)
                Text("Goal").fixedSize()
                Text("Time").fixedSize()
                if let measure { Text(measure.style == .pace ? "Pace" : "Speed").fixedSize() }
                Text("HR").fixedSize()
            }
            .appFont(.caption).foregroundStyle(.secondary)
            ForEach(steps) { step in
                // A line above every row, the first under the header; in a Grid a view that is no row spans the columns.
                Divider()
                GridRow {
                    VStack(alignment: .leading, spacing: 0) {
                        // The values keep their size; the step's name is what gives way in a narrow row.
                        Text(step.title).minimumScaleFactor(0.7)
                        if let repeatText = step.repeatText {
                            Text(repeatText).appFont(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    // A modifier on a GridRow reaches every cell, so the row is read once, from its first cell.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(step.repeatText.map { "\(step.title), \($0)" } ?? step.title)
                    .accessibilityValue(Self.spokenText(of: step, measure: measure))
                    .highlightsStretchAccessibly(step.id, of: $highlighted, isEnabled: isShown(step))
                    Text(step.goal).fixedSize().foregroundStyle(.secondary).accessibilityHidden(true)
                    cells(of: step)
                }
                .appFont(.subheadline).monospacedDigit()
                .highlightsStretch(step.id, of: $highlighted, isEnabled: isShown(step))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // One line each: a cell that wraps squeezes the other columns.
        .lineLimit(1)
    }

    private func isShown(_ step: ActivityPlanComparison.StepRow) -> Bool {
        step.recordedStepID.map(shownStepIDs.contains) ?? false
    }

    /// The recorded cells, or "Skipped" across them, or a dash when nothing was recorded.
    @ViewBuilder
    private func cells(of step: ActivityPlanComparison.StepRow) -> some View {
        let columns = measure == nil ? 2 : 3
        if step.isSkipped {
            Text("Skipped").foregroundStyle(.orange).gridCellColumns(columns).gridCellAnchor(.center)
                .accessibilityHidden(true)
        } else if let actual = step.actual {
            Text(actual.duration).fixedSize().foregroundStyle(WorkoutColors.duration).accessibilityHidden(true)
            if measure != nil {
                ActivityFigure.textWithSmallUnit(actual.paceText(in: measure) ?? "–").fixedSize().foregroundStyle(Color.blue).accessibilityHidden(true)
            }
            // Without the unit, which the header's "HR" stands for: with it the table is wider than a narrow row.
            Text(actual.averageHeartRate.map { "\($0)" } ?? "–").fixedSize().foregroundStyle(Color.red).accessibilityHidden(true)
        } else {
            Text("–").gridCellColumns(columns).gridCellAnchor(.center).accessibilityHidden(true)
        }
    }

    /// What VoiceOver reads for a row: the goal, then what was done, or that the step was skipped or not recorded.
    static func spokenText(of step: ActivityPlanComparison.StepRow, measure: ActivityPaceMeasure?) -> String {
        let goal = "Goal \(step.goal)"
        if step.isSkipped { return "\(goal), skipped" }
        guard let actual = step.actual else { return "\(goal), not recorded" }
        let heartRate = actual.averageHeartRate.map { ", average heart rate \($0) beats per minute" } ?? ""
        let pace = actual.paceText(in: measure).map { ", \(measure?.style == .speed ? "speed" : "pace") \($0)" } ?? ""
        return "\(goal), time \(actual.duration)\(pace)\(heartRate)"
    }
}
