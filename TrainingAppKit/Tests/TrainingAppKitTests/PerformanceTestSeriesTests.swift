import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("Performance test series")
struct PerformanceTestSeriesTests {
    private let course = UUID()

    private func test(
        day: Int, seconds: TimeInterval, purpose: WorkoutPurpose = .climbTimeTrial, course: UUID? = nil,
        meters: Double = 2000, drift: Double? = nil, snow: Bool = false
    ) -> PerformanceTestSeries.Measured {
        .init(
            result: PerformanceTestResult(
                purpose: purpose, activityID: UUID(), activityStart: Date(timeIntervalSince1970: Double(day) * 86_400),
                seconds: seconds, distanceMeters: meters, averageHeartRateBPM: 168, elevationAscendedMeters: 200,
                driftPercent: drift, isGradeAdjusted: false, isEstimated: false, weather: nil,
                tags: snow ? [ActivityTag("snow")].compactMap { $0 } : []),
            planID: UUID(), courseID: course)
    }

    private func series(_ tests: [PerformanceTestSeries.Measured]) -> [PerformanceTestSeries] {
        PerformanceTestSeries.make(
            tests, courseNames: [course: "Hill"], system: .metric, timeZone: .gmt, locale: Locale(identifier: "en_GB"))
    }

    @Test("results on one course are one series, newest first, each compared with the last under its conditions")
    func snow() throws {
        let tests = [
            test(day: 1, seconds: 743, course: course), test(day: 2, seconds: 820, course: course, snow: true),
            test(day: 3, seconds: 725, course: course),
        ]

        let found = try #require(series(tests).first)

        #expect(series(tests).count == 1)
        #expect(found.title == "Climb Time Trial · Hill")
        #expect(found.entries.map(\.changeText) == ["18 s faster", "First in snow", "First one"])
        #expect(found.entries.first?.valueText == "12:05")
    }

    @Test("another course, or a climb of another size without one, is another series")
    func split() {
        let tests = [
            test(day: 1, seconds: 743, course: course), test(day: 2, seconds: 743),
            test(day: 3, seconds: 900, meters: 3000),
        ]

        #expect(series(tests).count == 3)
    }

    @Test("a drift run's figure is its drift, and its title says how long it is")
    func drift() throws {
        let found = try #require(series([test(day: 1, seconds: 1800, purpose: .driftRun, drift: 4.1)]).first)

        #expect(found.title == "Drift Run 30 min")
        #expect(found.entries.first?.value == 4.1)
        #expect(found.isLowerBetter)
    }
}
