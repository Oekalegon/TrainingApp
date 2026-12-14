import Foundation
import os
import TrainingCore

/// Fills in the elevation, cadence, running dynamics and power series of activities imported before they were read
/// (IOS-127, IOS-129, IOS-128), after the route catch-up: elevation comes from the stored routes.
enum SeriesBackfill {
    /// How many activities one pass handles, so an import never waits long behind one.
    static let batch = 20
    private static let logger = Logger(subsystem: "TrainingApp", category: "Series")

    /// Runs `pass` in batches: first without a reader, which only works out elevation and needs no access to anything,
    /// then with `reader` for the cadence. A pass that throws (cadence not asked for yet) or changes nothing ends its
    /// round, so what can't be read is tried again after a later catch-up.
    ///
    /// - Returns: How many activities were changed, so the caller can offer them to the Mac.
    @discardableResult
    static func run(
        isolation: isolated (any Actor)? = #isolation, reader: any WorkoutSeriesReading,
        _ pass: ((any WorkoutSeriesReading)?, Int) async throws -> SeriesBackfillResult
    ) async -> Int {
        var updated = 0
        for source in [nil, reader] {
            do {
                var result: SeriesBackfillResult
                repeat {
                    result = try await pass(source, batch)
                    updated += result.updated
                } while result.updated > 0 && result.remaining > 0
            } catch {
                logger.error("Series backfill failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        return updated
    }
}
