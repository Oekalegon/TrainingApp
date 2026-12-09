import Charts
import SwiftUI
import TrainingCore

/// The splits as a bar chart (IOS-124): one horizontal bar per kilometre or mile, longer the faster, with the split's
/// number in the bar and its figure after it. On the pace card and on the pace detail screen.
struct ActivitySplitsChart: View {
    let splits: [ActivitySplit]
    let measure: ActivityPaceMeasure
    let system: DistanceSystem

    /// The bars' room in the chart: a bar is at most this long, the rest is for the figure after it.
    private static let barRoom = 1.3
    private static let rowHeight: CGFloat = 28

    var body: some View {
        let values = splits.map(\.value)
        let best = (measure.style == .pace ? values.min() : values.max()) ?? 1
        Chart(splits) { split in
            BarMark(
                x: .value("Length", ActivityPaceDetailScreen.barFraction(split.value, best: best, style: measure.style)),
                y: .value("Split", label(split)), height: .fixed(Self.rowHeight - 6)
            )
            .foregroundStyle(Color.blue.opacity(0.45))
            .clipShape(Capsule())
            .annotation(position: .overlay, alignment: .leading, spacing: 0) {
                Text(label(split))
                    .font(.caption.weight(.medium)).monospacedDigit()
                    .foregroundStyle(.white)
                    .padding(.leading, 8)
            }
            .annotation(position: .trailing, spacing: 6) {
                Text(measure.figureText(split.value))
                    .font(.caption.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .chartXScale(domain: 0...Self.barRoom)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: CGFloat(splits.count) * Self.rowHeight + 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Splits")
        .accessibilityValue(splits.map { "\(label($0)): \(measure.text($0.value))" }.joined(separator: ", "))
    }

    /// "3", or "7 · 0.4 km" for the short last one.
    private func label(_ split: ActivitySplit) -> String {
        split.isPartial ? "\(split.id) · \(WorkoutBlockCard.distanceText(split.meters, in: system))" : "\(split.id)"
    }
}
