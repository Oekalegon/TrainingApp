import Foundation
import os

/// Fills in the best efforts of runs stored before they were worked out (IOS-139, IOS-140), after launch.
enum BestEffortsBackfill {
    private static let logger = Logger(subsystem: "TrainingApp", category: "BestEfforts")

    /// Runs `backfill`. A failure is only logged: the runs then have no best efforts until a later launch.
    static func run(isolation: isolated (any Actor)? = #isolation, _ backfill: () async throws -> Int) async {
        do {
            let count = try await backfill()
            if count > 0 { logger.info("Worked out the best efforts of \(count, privacy: .public) runs") }
        } catch {
            logger.error("Best efforts backfill failed: \(error.localizedDescription, privacy: .public)")
        }
    }
}
