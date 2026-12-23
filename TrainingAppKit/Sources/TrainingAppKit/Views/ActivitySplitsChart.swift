import Charts
import SwiftUI
import TrainingCore

/// The splits as a bar chart (IOS-124): one horizontal bar per kilometre or mile, longer the faster, with the split's
/// number before it and its figure after it (a short last split also says its distance in the bar). On the pace card and on the pace detail screen.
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
                y: .value("Split", "\(split.id)"), height: .fixed(Self.rowHeight - 6)
            )
            .foregroundStyle(Color.blue.opacity(0.45))
            .annotation(position: .overlay, alignment: .leading, spacing: 0) {
                // A short last split says how long it was, inside its bar.
                if split.isPartial {
                    Text(ActivityDistanceTrack.axisText(meters: split.meters, in: system))
                        .appFont(.caption.weight(.medium)).monospacedDigit()
                        .foregroundStyle(.white)
                        .padding(.leading, 8)
                }
            }
            .annotation(position: .leading, spacing: 6) {
                Text("\(split.id)")
                    .appFont(.caption.weight(.medium)).monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            .annotation(position: .trailing, spacing: 6) {
                Text(measure.figureText(split.value))
                    .appFont(.caption.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        // Room before the bars (x = 0) for the split numbers.
        .chartXScale(domain: -0.1...Self.barRoom)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .frame(height: CGFloat(splits.count) * Self.rowHeight + 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Splits")
        .accessibilityValue(splits.map { "\("\($0.id)"): \(measure.text($0.value))" }.joined(separator: ", "))
    }
}
