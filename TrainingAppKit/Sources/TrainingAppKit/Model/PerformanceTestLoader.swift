import Foundation
import os
import TrainingCore

/// Measures the performance test an activity completed and finds the last one to compare it with (TRN-64). Shared by the
/// iPhone's screens and the Mac's info panel. Nothing is stored: it is worked out each time it is shown.
///
/// A test compares only with an earlier one of the same kind, on the same course, and alike in snow. Drift runs must also
/// be about as long, and both be grade-adjusted or neither. Climbs must be about as long and as high, since two climbs
/// without a course would otherwise pass for one.
enum PerformanceTestLoader {
    private static let logger = Logger(subsystem: "TrainingApp", category: "PerformanceTest")

    /// How far apart two drift runs' steady parts may be in length, as a fraction.
    private static let driftLengthTolerance = 0.05
    /// How far apart two climbs' distance and ascent may be, as fractions; wide enough for GPS and barometer noise.
    private static let climbDistanceTolerance = 0.07
    private static let climbAscentTolerance = 0.15

    /// The test `activity` completed; `nil` when its plan isn't a performance test, or a read fails (logged).
    ///
    /// - Parameters:
    ///   - activity: The done activity.
    ///   - model: Where plans, workouts and runs are read from.
    ///   - distanceSystem: Kilometres or miles for the pace.
    ///   - calendar: Decides a race's day, whose course a plan without its own takes; the athlete's by default.
    @MainActor
    static func load(
        forActivity activity: Activity, model: TrainingModel, distanceSystem: DistanceSystem = .deviceDefault,
        calendar: Calendar? = nil, locale: Locale = .current
    ) async -> PerformanceTestSummary? {
        guard let planID = activity.linkedPlanID else { return nil }
        do {
            // The whole store: both this plan and the earlier tests may be outside the loaded window.
            let plans = try await model.stores.planStore.plans(in: .distantPast ... .distantFuture)
            let purposes = Dictionary(model.workouts.map { ($0.id, $0.purpose) }, uniquingKeysWith: { first, _ in first })
            guard let plan = plans.first(where: { $0.id == planID }), let purpose = purposes[plan.workoutID],
                  purpose != .general, purpose != .maxHRTest else { return nil }
            let result: PerformanceTestResult
            do {
                guard let measured = try await model.performanceTestResult(forActivity: activity.id) else { return nil }
                result = measured
            } catch let error as FieldTestError {
                return .failure(error, purpose: purpose)
            }

            let calendar = calendar ?? MicroCycleViewModel.calendar(for: model.athlete)
            let races = try await model.stores.raceStore.races(in: .distantPast ... .distantFuture)
            let course = model.courseID(for: plan, among: races, calendar: calendar)
            let ids = plans.filter {
                $0.id != planID && purposes[$0.workoutID] == purpose && model.courseID(for: $0, among: races, calendar: calendar) == course
            }.compactMap(\.completedActivityID)
            let earlierRuns = try await model.stores.activityStore.activities(ids: ids).values
                .filter { $0.start < activity.start }
                .sorted { $0.start > $1.start }
            var earlier: PerformanceTestResult?
            for run in earlierRuns {
                // One that can't be measured is passed over.
                guard let candidate = try? await model.performanceTestResult(forActivity: run.id),
                      isComparable(candidate, with: result) else { continue }
                earlier = candidate
                break
            }
            return .make(
                result, earlier: earlier, system: distanceSystem, timeZone: model.athlete.timeZone, locale: locale)
        } catch {
            logger.error("Performance test failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    static func isComparable(_ earlier: PerformanceTestResult, with result: PerformanceTestResult) -> Bool {
        earlier.isSnowTagged == result.isSnowTagged && isSameShape(earlier, as: result)
    }

    /// Whether two results are of the same test as far as the runs themselves tell: the same kind, and for drift runs
    /// and climbs about as big. Snow is left out, and so is the course, which the caller knows.
    static func isSameShape(_ earlier: PerformanceTestResult, as result: PerformanceTestResult) -> Bool {
        guard earlier.purpose == result.purpose else { return false }
        if result.purpose == .climbTimeTrial {
            return isClose(earlier.distanceMeters, result.distanceMeters, within: climbDistanceTolerance)
                && isClose(earlier.elevationAscendedMeters, result.elevationAscendedMeters, within: climbAscentTolerance)
        }
        guard result.purpose == .driftRun else { return true }
        return earlier.isGradeAdjusted == result.isGradeAdjusted
            && abs(earlier.seconds - result.seconds) <= result.seconds * driftLengthTolerance
    }

    /// Whether two figures differ by no more than `tolerance` of the second; a figure either lacks doesn't tell them apart.
    private static func isClose(_ first: Double?, _ second: Double?, within tolerance: Double) -> Bool {
        guard let first, let second else { return true }
        return abs(first - second) <= second * tolerance
    }
}
