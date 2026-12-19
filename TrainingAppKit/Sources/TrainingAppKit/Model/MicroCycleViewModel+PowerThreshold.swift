import Foundation
import os

extension MicroCycleViewModel {
    private static let powerThresholdLogger = Logger(subsystem: "TrainingApp", category: "PowerThreshold")

    /// Writes the threshold power the athlete's recent runs and rides call for (IOS-187), after an import.
    ///
    /// The kit works the weekly estimates out from the stored power efforts and writes a new dated entry only when the
    /// estimate has moved more than 3 % for two weeks and nothing more reliable (a fresh test) is in effect, so most
    /// calls change nothing. A failure is only logged: the threshold stays as it was until the next import.
    ///
    /// - Parameter today: The day to estimate for.
    /// - Returns: Whether a threshold was written.
    @discardableResult
    func updatePowerThresholdsIfDue(asOf today: Date = .now) async -> Bool {
        do {
            return try await model.updateEstimatedPowerThresholds(asOf: today)
        } catch {
            Self.powerThresholdLogger.error(
                "Power threshold update failed: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }
}
