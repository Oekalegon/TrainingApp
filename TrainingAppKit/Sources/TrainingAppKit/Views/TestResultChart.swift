import Charts
import SwiftUI

/// A test's results by date (TRN-58): a line through the runs without snow, snow runs as hollow points.
struct TestResultChart: View {
    let series: PerformanceTestSeries
    /// The small graph on a list row: no axes.
    var isCompact = false

    var body: some View {
        let entries = series.entries.filter { $0.value != nil }
        Chart {
            ForEach(entries.filter { !$0.isSnow }) { entry in
                LineMark(x: .value("Date", entry.date), y: .value(series.valueLabel, entry.value ?? 0))
                    .foregroundStyle(Color.blue.opacity(0.6))
            }
            ForEach(entries) { entry in
                PointMark(x: .value("Date", entry.date), y: .value(series.valueLabel, entry.value ?? 0))
                    .symbol {
                        let size: CGFloat = isCompact ? 5 : 9
                        if entry.isSnow {
                            Circle().strokeBorder(Color.blue, lineWidth: 1.5).frame(width: size, height: size)
                        } else {
                            Circle().fill(Color.blue).frame(width: size, height: size)
                        }
                    }
                    .accessibilityLabel(entry.dateText + (entry.isSnow ? ", in snow" : ""))
                    .accessibilityValue(entry.valueText)
            }
        }
        .chartYScale(domain: .automatic(includesZero: false, reversed: series.isLowerBetter))
        .chartYAxis(.hidden)
        .chartXAxis(isCompact ? .hidden : .automatic)
    }
}
