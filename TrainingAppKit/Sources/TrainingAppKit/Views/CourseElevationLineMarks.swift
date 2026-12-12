import Charts
import SwiftUI
import TrainingCore

/// A course's altitude against the distance (IOS-157), filled under it in the colour of its grade zone, as
/// ``ActivityElevationLineMarks`` draws a workout's against the time. The x values are metres along the course.
struct CourseElevationLineMarks: ChartContent {
    let elevation: CourseElevation
    let system: DistanceSystem
    var lineWidth: CGFloat = 1.5

    var body: some ChartContent {
        let base = elevation.yDomain(in: system).lowerBound
        ForEach(elevation.fills) { fill in
            if let color = fill.zone.color {
                ForEach(fill.points, id: \.distance) { point in
                    AreaMark(
                        x: .value("Distance", point.distance), yStart: .value("Base", base),
                        yEnd: .value("Elevation", ActivityElevation.plotted(point.meters, in: system)),
                        series: .value("Fill", "fill \(fill.id)")
                    )
                    .foregroundStyle(LinearGradient(
                        colors: [color.opacity(0.45), color.opacity(0)], startPoint: .top, endPoint: .bottom))
                }
            }
        }
        ForEach(elevation.points, id: \.distance) { point in
            LineMark(
                x: .value("Distance", point.distance),
                y: .value("Elevation", ActivityElevation.plotted(point.meters, in: system)),
                series: .value("Line", "line")
            )
            .foregroundStyle(WorkoutColors.elevation)
            .lineStyle(StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
        }
    }
}

extension View {
    /// The distance axis of a course's chart: about `count` ticks, written in the athlete's distance unit.
    func courseDistanceAxis(system: DistanceSystem, count: Int = 4) -> some View {
        chartXAxis {
            AxisMarks(values: .automatic(desiredCount: count)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let meters = value.as(Double.self) {
                        Text(ActivityDistanceTrack.axisText(meters: meters, in: system))
                    }
                }
            }
        }
    }
}
