import Charts
import SwiftUI

/// Shades the days of the Mac's graph whose figures lack workouts that weren't uploaded (MAC-101), from a dashed
/// line at the first of them. The text above the charts says the same, for those who can't see it.
struct IncompleteMarks: ChartContent {
    let range: ClosedRange<Date>?

    var body: some ChartContent {
        if let range {
            RectangleMark(
                xStart: .value("Incomplete from", range.lowerBound), xEnd: .value("Incomplete to", range.upperBound)
            )
            .foregroundStyle(Color.yellow.opacity(0.1))
            RuleMark(x: .value("Incomplete from", range.lowerBound))
                .foregroundStyle(Color.yellow)
                .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
        }
    }
}
