import Charts
import SwiftUI
import TrainingCore

/// The altitude line, filled under it in the colour of its grade zone, for the card's small chart and the detail screen's large one (IOS-130).
struct ActivityElevationLineMarks: ChartContent {
    let elevation: ActivityElevation
    let system: DistanceSystem
    var lineWidth: CGFloat = 1.5

    var body: some ChartContent {
        let base = elevation.yDomain(in: system).lowerBound
        // Under the line, the colour of the zone, a series for each stretch in one zone, since a series has one colour.
        // Drawn first so the line lies over it.
        ForEach(elevation.fills) { fill in
            if let color = fill.zone.color {
                ForEach(fill.points, id: \.elapsed) { point in
                    AreaMark(
                        x: .value("Time", point.elapsed), yStart: .value("Base", base),
                        yEnd: .value("Elevation", ActivityElevation.plotted(point.meters, in: system)),
                        series: .value("Fill", "fill \(fill.id)")
                    )
                    .foregroundStyle(LinearGradient(
                        colors: [color.opacity(0.45), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                }
            }
        }
        ForEach(Array(elevation.points.enumerated()), id: \.offset) { _, point in
            LineMark(
                x: .value("Time", point.elapsed),
                y: .value("Elevation", ActivityElevation.plotted(point.meters, in: system)),
                series: .value("Segment", point.segment)
            )
            .foregroundStyle(WorkoutColors.elevation)
            .lineStyle(StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
        }
        // A reading alone in its segment is a dot: a line needs two points.
        let counts = Dictionary(elevation.points.map { ($0.segment, 1) }, uniquingKeysWith: +)
        ForEach(elevation.points.filter { counts[$0.segment] == 1 }, id: \.elapsed) { point in
            PointMark(x: .value("Time", point.elapsed), y: .value("Elevation", ActivityElevation.plotted(point.meters, in: system)))
                .symbolSize(12)
                .foregroundStyle(WorkoutColors.elevation)
        }
    }
}
