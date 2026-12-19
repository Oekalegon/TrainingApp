import Foundation
import os

extension MicroCycleViewModel {
    private static let gradeCostLogger = Logger(subsystem: "TrainingApp", category: "GradeCost")

    /// Starts the weekly fit of the personal grade-cost curve (IOS-189) after an import, without waiting for it.
    ///
    /// The fit reads twelve weeks of runs with their samples and takes seconds, so an import doesn't wait for it: it
    /// runs in a task of its own. The kit makes a fit at most once a week and remembers an attempt that found too few
    /// runs until the app is relaunched, so calling this after every import costs a date comparison.
    ///
    /// - Parameter today: The day to fit for.
    func startGradeCostFitIfDue(asOf today: Date = .now) {
        Task { [weak self] in await self?.updateGradeCostFitIfDue(asOf: today) }
    }

    /// Fits the personal grade-cost curve if a week has passed since the last fit, and waits for the result.
    ///
    /// A failure is only logged: the curve in effect stays as it was and the next import tries again.
    ///
    /// - Parameter today: The day to fit for.
    /// - Returns: Whether a fit was recorded.
    @discardableResult
    func updateGradeCostFitIfDue(asOf today: Date = .now) async -> Bool {
        do {
            return try await model.updateGradeCostFit(asOf: today)
        } catch {
            Self.gradeCostLogger.error("Grade cost fit failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
