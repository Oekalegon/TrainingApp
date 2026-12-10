import SwiftUI
import TrainingCore

/// The planned steps as a table on the planned workout detail screen (IOS-141), in the manner of ``ActivitySplitsTable``: a
/// row per step, repetitions expanded, with what the step asked for and the time, pace and average heart rate it got, under a
/// header row with a line between the rows. Time, pace and heart rate wear the colors the activity's details give them; what
/// was planned is secondary.
struct ActivityIntervalsTable: View {
    let steps: [ActivityPlanComparison.StepRow]

    var body: some View {
        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                Text("Step").gridColumnAlignment(.leading)
                Text("Goal")
                Text("Time")
                Text("Pace")
                Text("HR")
            }
            .font(.caption).foregroundStyle(.secondary)
            ForEach(steps) { step in
                // A line above every row, the first under the header; in a Grid a view that is no row spans the columns.
                Divider()
                GridRow {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(step.title).lineLimit(1).minimumScaleFactor(0.8)
                        if let repeatText = step.repeatText {
                            Text(repeatText).font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .gridColumnAlignment(.leading)
                    Text(step.goal).foregroundStyle(.secondary)
                    cells(of: step)
                }
                .font(.subheadline).monospacedDigit()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(step.repeatText.map { "\(step.title), \($0)" } ?? step.title)
                .accessibilityValue(Self.spokenText(of: step))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The three recorded cells, or "Skipped" over them, or dashes when nothing was recorded.
    @ViewBuilder
    private func cells(of step: ActivityPlanComparison.StepRow) -> some View {
        if step.isSkipped {
            Text("Skipped").foregroundStyle(.orange).gridCellColumns(3)
        } else if let actual = step.actual {
            Text(actual.duration).foregroundStyle(WorkoutColors.duration)
            Text(actual.averagePace ?? "–").foregroundStyle(Color.blue)
            Text(actual.averageHeartRate.map { "\($0) bpm" } ?? "–").foregroundStyle(Color.red)
        } else {
            Text("–").gridCellColumns(3)
        }
    }

    /// What VoiceOver reads for a row: the goal, then what was done, or that the step was skipped or not recorded.
    static func spokenText(of step: ActivityPlanComparison.StepRow) -> String {
        let goal = "Goal \(step.goal)"
        if step.isSkipped { return "\(goal), skipped" }
        guard let actual = step.actual else { return "\(goal), not recorded" }
        let heartRate = actual.averageHeartRate.map { ", average heart rate \($0) beats per minute" } ?? ""
        let pace = actual.averagePace.map { ", pace \($0)" } ?? ""
        return "\(goal), time \(actual.duration)\(pace)\(heartRate)"
    }
}
