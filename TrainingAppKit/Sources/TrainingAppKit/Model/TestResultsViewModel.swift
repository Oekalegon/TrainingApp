import Foundation
import Observation
import os
import TrainingCore

/// Every done performance test, by series (TRN-58). Nothing is stored: the results are measured each time.
@MainActor @Observable
final class TestResultsViewModel {
    private static let logger = Logger(subsystem: "TrainingApp", category: "PerformanceTest")

    let model: TrainingModel
    /// `nil` until ``load(distanceSystem:locale:)`` has finished once.
    private(set) var series: [PerformanceTestSeries]?
    /// Why the results couldn't be read.
    private(set) var errorMessage: String?

    init(model: TrainingModel) {
        self.model = model
    }

    /// Reads and measures every done test. One that can't be measured is left out; its activity says why.
    func load(distanceSystem: DistanceSystem = .deviceDefault, locale: Locale = .current) async {
        do {
            let plans = try await model.stores.planStore.plans(in: .distantPast ... .distantFuture)
            let purposes = Dictionary(model.workouts.map { ($0.id, $0.purpose) }, uniquingKeysWith: { first, _ in first })
            let calendar = MicroCycleViewModel.calendar(for: model.athlete)
            let races = try await model.stores.raceStore.races(in: .distantPast ... .distantFuture)
            var measured: [PerformanceTestSeries.Measured] = []
            for plan in plans {
                guard let activityID = plan.completedActivityID, let purpose = purposes[plan.workoutID],
                      purpose != .general, purpose != .maxHRTest,
                      let result = try? await model.performanceTestResult(forActivity: activityID) else { continue }
                measured.append(.init(
                    result: result, planID: plan.id, courseID: model.courseID(for: plan, among: races, calendar: calendar)))
            }
            guard !Task.isCancelled else { return }
            series = PerformanceTestSeries.make(
                measured, courseNames: Dictionary(model.courses.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first }),
                system: distanceSystem, timeZone: model.athlete.timeZone, locale: locale)
            errorMessage = nil
        } catch {
            Self.logger.error("Test results failed: \(error.localizedDescription, privacy: .public)")
            errorMessage = "Couldn't read your test results: \(error.localizedDescription)"
        }
    }
}
