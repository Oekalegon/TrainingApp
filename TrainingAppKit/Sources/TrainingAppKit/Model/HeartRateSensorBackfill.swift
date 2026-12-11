import Foundation
import os

/// Reads the heart-rate sensors of workouts imported before they were (IOS-151), after launch.
enum HeartRateSensorBackfill {
    private static let logger = Logger(subsystem: "TrainingApp", category: "HeartRateSensors")

    /// Runs `backfill`. A failure is only logged: the activities then have no sensors until a later launch. Only the
    /// count is logged, as sensor names can contain the athlete's own.
    static func run(isolation: isolated (any Actor)? = #isolation, _ backfill: () async throws -> Int) async {
        do {
            let count = try await backfill()
            if count > 0 { logger.info("Read the heart-rate sensors of \(count, privacy: .public) activities") }
        } catch {
            logger.error("Heart-rate sensor backfill failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
