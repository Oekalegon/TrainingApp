import SwiftUI
import TrainingCore

/// The splits as a table under the splits chart (IOS-138): a row per kilometre or mile with its time, its pace or speed
/// and its average heart rate, under a header row, with a line between the rows. The time is in the duration's color and the pace in the pace chart's blue,
/// as in the activity's details; the last, shorter split says how far it went in place of its number.
struct ActivitySplitsTable: View {
    let rows: [ActivitySplitRow]
    let measure: ActivityPaceMeasure
    var system: DistanceSystem = .deviceDefault
    /// The split highlighted on the chart above.
    @Binding var highlighted: Int?

    /// Whether a column of grade-adjusted pace is shown (IOS-133): only a hilly run has one.
    private var showsGradeAdjusted: Bool { rows.contains { $0.gradeAdjustedValue != nil } }

    var body: some View {
        ActivityTableSizing { table }
    }

    private var table: some View {
        Grid(alignment: .trailing, horizontalSpacing: 16, verticalSpacing: 6) {
            GridRow {
                Text(unitTitle).gridColumnAlignment(.leading)
                Text("Time")
                Text(measure.style == .pace ? "Pace" : "Speed")
                if showsGradeAdjusted { Text("GAP").accessibilityLabel("Grade-adjusted pace") }
                Text("Heart Rate")
            }
            .appFont(.caption).foregroundStyle(.secondary)
            ForEach(rows) { row in
                // A line above every row, the first under the header; in a Grid a view that is no row spans the columns.
                Divider()
                GridRow {
                    // A modifier on a GridRow reaches every cell, so the row is read once, from its first cell.
                    Text(number(of: row.split)).foregroundStyle(.secondary)
                        .accessibilityLabel(number(of: row.split))
                        .accessibilityValue(row.spokenText(measure: measure))
                        .highlightsStretchAccessibly(row.id, of: $highlighted, isEnabled: row.span != nil)
                    Group {
                        Text(WorkoutBlockCard.durationText(row.split.seconds)).foregroundStyle(WorkoutColors.duration)
                        ActivityFigure.textWithSmallUnit(measure.text(row.split.value)).foregroundStyle(Color.blue)
                        if showsGradeAdjusted {
                            (row.gradeAdjustedValue.map { ActivityFigure.textWithSmallUnit(measure.text($0)) } ?? Text("–"))
                                .foregroundStyle(Color.cyan)
                        }
                        Text(row.averageBPM.map { "\($0)" } ?? "–").foregroundStyle(Color.red)
                    }
                    .accessibilityHidden(true)
                }
                .appFont(.subheadline).monospacedDigit()
                .highlightsStretch(row.id, of: $highlighted, isEnabled: row.span != nil)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// What a row's first cell counts: "Km", "Mile", or "Split" where the unit is neither.
    private var unitTitle: LocalizedStringKey {
        switch measure.unitMeters {
        case 1000: "Km"
        case 1609.344: "Mile"
        default: "Split"
        }
    }

    private func number(of split: ActivitySplit) -> String {
        split.isPartial ? ActivityDistanceTrack.axisText(meters: split.meters, in: system) : "\(split.id)"
    }
}
