import SwiftUI
import TrainingCore

/// The time in each zone as a table under the heart rate card's histogram: a row per zone with its range, the time in it
/// and its share, and one for the time below zone 1, in the manner of ``ActivitySplitsTable``.
struct ActivityZonesTable: View {
    let rows: [ActivityZoneRow]

    /// The range is left out where the table with it doesn't fit: on a narrow screen, or at large text sizes. Where the
    /// rest doesn't fit either, the text stops growing, as in the other tables (``ActivityTableSizing``).
    var body: some View {
        ViewThatFits(in: .horizontal) {
            table(showsRange: true)
            ActivityTableSizing { table(showsRange: false) }
        }
        .dynamicTypeSize(...ActivityTextSize.largest)
    }

    private func table(showsRange: Bool) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                Text("Zone").gridColumnAlignment(.leading)
                if showsRange { Text("Range") }
                Text("Time")
                Text("Share")
            }
            .appFont(.caption).foregroundStyle(.secondary)
            ForEach(rows) { row in
                // A line above every row, the first under the header; in a Grid a view that is no row spans the columns.
                Divider()
                GridRow {
                    // A modifier on a GridRow reaches every cell, so the row is read once, from its first cell.
                    HStack(spacing: 6) {
                        Circle().fill(row.zone?.color ?? .gray).frame(width: 8, height: 8)
                        Text(row.zone.map { "\($0.rawValue) · \($0.displayName)" } ?? "Below Zone 1").lineLimit(1)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(row.zone.map { "Zone \($0.rawValue), \($0.displayName)" } ?? "Below Zone 1")
                    .accessibilityValue(spoken(row))
                    Group {
                        if showsRange { ActivityFigure.textWithSmallUnit(row.rangeText, unitWeight: .regular).foregroundStyle(.secondary) }
                        Text(WorkoutBlockCard.durationText(row.seconds)).foregroundStyle(WorkoutColors.duration)
                        Text(row.percentText)
                    }
                    .accessibilityHidden(true)
                }
                // One line each: a table that would wrap doesn't fit, and the one without the range is taken.
                .lineLimit(1)
                .appFont(.subheadline).monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func spoken(_ row: ActivityZoneRow) -> String {
        let range = row.bpmRange.map {
            let upper = Int($0.upperBound.rounded())
            return row.isOpenBelow
                ? "under \(upper) beats per minute, "
                : "\(Int($0.lowerBound.rounded())) to \(upper) beats per minute, "
        } ?? ""
        return range + "\(WorkoutBlockCard.durationText(row.seconds)), \(row.percentText)"
    }
}
