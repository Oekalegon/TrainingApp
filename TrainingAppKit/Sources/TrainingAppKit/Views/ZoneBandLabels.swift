import Charts
import SwiftUI
import TrainingCore

/// The zone names a Form chart writes at the trailing end of each ``TSBZoneBand``, shared by
/// `FitnessChartView` and the metric detail's Form chart so both place them alike.
///
/// A name that would run into a race's circle at the top of the plot (``RaceChartMarkers``) is moved to the left of
/// that circle: a race in the last days of the window otherwise covered the top zone's name.
struct ZoneBandLabels: View {
    let races: [Race]
    let proxy: ChartProxy
    let plotArea: CGRect

    /// The width a name is laid out in, trailing-aligned.
    static let labelWidth: CGFloat = 70
    /// Half the height of a line of `.caption2`.
    private static let halfLineHeight: CGFloat = 7
    private static let trailingInset: CGFloat = 3

    var body: some View {
        let markers = races.compactMap { RaceChartMarkers.centerX(for: $0, proxy: proxy, plotWidth: plotArea.width) }
        ForEach(TSBZoneBand.all, id: \.label) { band in
            if let y = proxy.position(forY: (band.lowerBound + band.upperBound) / 2) {
                let isLevelWithMarkers = y - Self.halfLineHeight < RaceChartMarkers.markerSize
                let trailing = Self.trailingEdge(
                    from: plotArea.width - Self.trailingInset,
                    avoiding: isLevelWithMarkers ? markers : []
                )
                Text(band.label)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(width: Self.labelWidth, alignment: .trailing)
                    .position(x: plotArea.minX + trailing - Self.labelWidth / 2, y: plotArea.minY + y)
            }
        }
    }

    /// Where a name ends, in the plot's own coordinates.
    ///
    /// - Parameters:
    ///   - edge: Where it ends when nothing is in the way.
    ///   - markerCenters: The horizontal centres of the race circles level with the name.
    /// - Returns: `edge`, or the left side of the circles the name would otherwise overlap. Never less than the
    ///   name's own width, which keeps it inside the plot.
    static func trailingEdge(from edge: CGFloat, avoiding markerCenters: [CGFloat]) -> CGFloat {
        let radius = RaceChartMarkers.markerSize / 2
        var trailing = edge
        // From the right, so that moving past one circle is checked against the next one to its left.
        for center in markerCenters.sorted(by: >)
        where center + radius > trailing - labelWidth && center - radius < trailing {
            trailing = center - radius
        }
        return max(trailing, labelWidth)
    }
}
