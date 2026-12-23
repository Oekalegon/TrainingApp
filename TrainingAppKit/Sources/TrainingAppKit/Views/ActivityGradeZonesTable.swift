import SwiftUI
import TrainingCore

/// The distance and time run in each grade zone, with the zone's colour and bounds.
struct ActivityGradeZonesTable: View {
    let zones: [ActivityGradeZoneTotal]
    let system: DistanceSystem
    /// Whether the table has a time column; a course, not yet run, has none (IOS-157).
    var showsTime = true

    var body: some View {
        // Its own height, never less, as the step table has it (IOS-120): a squeezed row would shrink its zone name.
        ActivityTableSizing { table }.fixedSize(horizontal: false, vertical: true)
    }

    private var table: some View {
        Grid(alignment: .trailing, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                Text("Zone").gridColumnAlignment(.leading)
                Text("Grade")
                Text("Distance")
                if showsTime { Text("Time") }
            }
            .appFont(.caption).foregroundStyle(.secondary)
            ForEach(zones) { total in
                Divider()
                GridRow {
                    // A modifier on a GridRow reaches every cell, so the row is read once, from its first cell.
                    HStack(spacing: 6) {
                        Circle().fill(total.zone.color ?? .gray).frame(width: 8, height: 8)
                        Text(total.zone.name).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(total.zone.name), \(total.zone.rangeText)")
                    .accessibilityValue(showsTime ? "\(distance(total)), \(WorkoutBlockCard.durationText(total.seconds))" : distance(total))
                    Group {
                        Text(total.zone.rangeText).foregroundStyle(.secondary)
                        ActivityFigure.textWithSmallUnit(distance(total)).foregroundStyle(WorkoutColors.distance)
                        if showsTime {
                            Text(WorkoutBlockCard.durationText(total.seconds)).foregroundStyle(WorkoutColors.duration)
                        }
                    }
                    .lineLimit(1)
                    .accessibilityHidden(true)
                }
                .appFont(.footnote).monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func distance(_ total: ActivityGradeZoneTotal) -> String {
        ActivityDistanceTrack.axisText(meters: total.meters, in: system)
    }
}
