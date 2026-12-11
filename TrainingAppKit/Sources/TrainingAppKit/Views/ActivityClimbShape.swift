import SwiftUI

/// A climb's profile in small, filled in the colours of its grade zones. All are as wide as each other and rise as far
/// as their average grade is of the steepest one's, so the steeper climb looks steeper however long it is.
struct ActivityClimbShape: View {
    let climb: ActivityClimb
    let steepest: Double

    var body: some View {
        Canvas { context, size in
            let steps = climb.grades.count
            guard steps > 0, steepest > 0, climb.heightMeters > 0 else { return }
            let width = size.width / CGFloat(steps)
            // A foot of its own under the lowest point, so the start of a climb is seen too.
            func y(_ height: Double) -> CGFloat {
                size.height - 2 - CGFloat(max(height, 0) / climb.heightMeters * abs(climb.grade) / steepest) * (size.height - 3)
            }
            for step in 0..<steps {
                let left = CGFloat(step) * width, right = left + width
                var piece = Path()
                piece.move(to: CGPoint(x: left, y: size.height))
                piece.addLine(to: CGPoint(x: left, y: y(climb.heights[step])))
                piece.addLine(to: CGPoint(x: right, y: y(climb.heights[step + 1])))
                piece.addLine(to: CGPoint(x: right, y: size.height))
                piece.closeSubpath()
                // Faded to transparent from the piece's top, as the fill under the charts' lines.
                let color = ActivityGradeZone(grade: climb.grades[step]).color ?? .gray
                context.fill(piece, with: .linearGradient(
                    Gradient(colors: [color.opacity(0.45), color.opacity(0)]),
                    startPoint: CGPoint(x: left, y: min(y(climb.heights[step]), y(climb.heights[step + 1]))),
                    endPoint: CGPoint(x: left, y: size.height)))
            }
            var line = Path()
            line.addLines(climb.heights.enumerated().map { CGPoint(x: CGFloat($0.offset) * width, y: y($0.element)) })
            context.stroke(line, with: .color(WorkoutColors.elevation), lineWidth: 1)
        }
        .frame(width: 32, height: 14)
    }
}
