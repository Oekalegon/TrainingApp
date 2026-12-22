import SwiftUI
import TrainingCore

/// "Expected Time in Zones" on the Planned Workout view (IOS-168): a row per zone with its colour, a bar as long as its
/// share, the time and the share, then the steps without a target in grey, in the manner of the activity's zones table
/// (``ActivityZonesTable``). A forecast's times are grey, as the Expected grid's forecasts are.
struct PlannedZonesCard: View {
    let zones: PlannedZoneRows

    var body: some View {
        ActivityTableSizing { table }.fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, 6)
    }

    private var table: some View {
        Grid(alignment: .trailing, horizontalSpacing: 10, verticalSpacing: 8) {
            ForEach(zones.rows) { row in
                GridRow {
                    HStack(spacing: 6) {
                        Circle().fill(color(row)).frame(width: 8, height: 8)
                        Text(row.zone.map { "\($0.rawValue) · \($0.displayName)" } ?? "No Target").lineLimit(1)
                    }
                    .gridColumnAlignment(.leading)
                    .foregroundStyle(row.zone == nil ? .secondary : .primary)
                    bar(row)
                    Text(WorkoutBlockCard.durationText(row.seconds))
                        // Grey for a forecast, for no target, and for a zone without time, which would stand out as much as one with.
                        .foregroundStyle(zones.isForecast || row.zone == nil || row.seconds == 0 ? Color.secondary : WorkoutColors.duration)
                    Text(row.percentText).foregroundStyle(.secondary)
                }
                .appFont(.subheadline).monospacedDigit().lineLimit(1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(row.zone.map { "Zone \($0.rawValue), \($0.displayName)" } ?? "No target")
                .accessibilityValue(spoken(row))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The bar, as long as the row's share against the largest one; nothing for a zone without time.
    private func bar(_ row: PlannedZoneRows.Row) -> some View {
        GeometryReader { proxy in
            let largest = zones.largestFraction
            let width = largest > 0 ? proxy.size.width * row.fraction / largest : 0
            Capsule().fill(color(row)).frame(width: max(width, row.seconds > 0 ? 3 : 0), height: 8)
                .frame(maxHeight: .infinity, alignment: .center)
        }
        .frame(minWidth: 40, maxWidth: .infinity)
        .frame(height: 12)
    }

    private func color(_ row: PlannedZoneRows.Row) -> Color {
        row.zone?.color ?? .gray
    }

    private func spoken(_ row: PlannedZoneRows.Row) -> String {
        let time = WorkoutBlockCard.durationText(row.seconds)
        return "\(zones.isForecast ? "about " : "")\(time), \(row.percentText)"
    }
}
