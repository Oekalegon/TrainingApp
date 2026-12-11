import SwiftUI
import Testing
import TrainingCore
@testable import TrainingAppKit

#if canImport(AppKit)
/// What the step table draws against what it asks for (IOS-120). Squeezed below its ideal height, the table shrank its
/// two-line step names, and the blank space that left above and below the card grew with the number of steps.
@MainActor
@Suite("ActivityIntervalsTable layout (IOS-120)")
struct ActivityIntervalsTableLayoutTests {
    /// Warm-up, then `repeats` work and recovery steps, each repetition on two lines ("Work", "1 of 12").
    private func steps(repeats: Int) -> [ActivityPlanComparison.StepRow] {
        let actual = WorkoutStepActual(
            duration: "0:08", distance: nil, averageHeartRate: "129", averagePace: "6:29 /km", wasGoalMet: nil, secondsPerKilometer: 389)
        func row(_ id: Int, _ title: String, repeatText: String?) -> ActivityPlanComparison.StepRow {
            ActivityPlanComparison.StepRow(
                id: id, title: title, goal: "0:08", target: nil, targetSymbol: nil, repeatText: repeatText,
                actual: actual, isSkipped: false, recordedStepID: id, completed: nil, onTarget: nil)
        }
        return [row(0, "Warm-up", repeatText: nil)] + (0..<repeats).flatMap { index in
            [row(1 + 2 * index, "Work", repeatText: "\(index + 1) of \(repeats)"),
             row(2 + 2 * index, "Recovery", repeatText: "\(index + 1) of \(repeats)")]
        }
    }

    /// The height the table is drawn at in a space of `proposed` points, and the one it asks for.
    private func heights(of steps: [ActivityPlanComparison.StepRow], proposed: CGFloat) -> (drawn: CGFloat, ideal: CGFloat) {
        final class Box { var height: CGFloat = 0 }
        let box = Box()
        let measure = ActivityPaceMeasure(sport: .running, system: .metric)
        func table() -> some View {
            ActivityIntervalsTable(steps: steps, measure: measure, highlighted: .constant(nil))
        }
        let ideal = NSHostingView(rootView: table().frame(width: 360)).fittingSize.height
        let squeezed = table()
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { box.height = $0 }
            .frame(width: 360, height: proposed, alignment: .top)
        let host = NSHostingView(rootView: squeezed)
        host.frame = NSRect(x: 0, y: 0, width: 360, height: proposed)
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        return (box.height, ideal)
    }

    @Test("with many steps the table is drawn as tall as it asks to be, however little room it is offered")
    func keepsItsHeight() {
        for repeats in [2, 12] {
            let result = heights(of: steps(repeats: repeats), proposed: 100)
            #expect(result.ideal > 100)
            #expect(abs(result.drawn - result.ideal) < 1, "\(repeats) repeats: drawn \(result.drawn), asked for \(result.ideal)")
        }
    }
}
#endif
