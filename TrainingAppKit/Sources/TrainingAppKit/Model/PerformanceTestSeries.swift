import Foundation
import TrainingCore

/// The results of one test over time (TRN-58): the same kind of test on the same course, and for drift runs and climbs
/// about as long and as high. Snow runs are part of it, and compare only with each other.
struct PerformanceTestSeries: Identifiable, Equatable {
    struct Entry: Identifiable, Equatable {
        /// The done activity.
        let id: UUID
        /// The planned workout it completed.
        let planID: UUID
        let date: Date
        let dateText: String
        let isSnow: Bool
        /// The figure that is graphed: seconds, percent of drift or beats a minute; `nil` without one.
        let value: Double?
        let valueText: String
        /// The change since the last result under the same conditions, or that it is the first.
        let changeText: String
        /// Temperature and average heart rate, as far as they are known; empty without either.
        let detail: String
    }

    /// The oldest result's activity, which stays the series' id as results are added.
    let id: UUID
    /// Such as "Climb Time Trial · Gulverkvegen".
    let title: String
    /// What the figure is, such as "Time".
    let valueLabel: String
    /// Whether a smaller figure is better, so the graph draws it higher.
    let isLowerBetter: Bool
    /// Newest first.
    let entries: [Entry]

    /// One done performance test, as measured.
    struct Measured {
        let result: PerformanceTestResult
        let planID: UUID
        let courseID: UUID?
    }

    /// The series of `measured`, the one with the newest result first.
    static func make(
        _ measured: [Measured], courseNames: [UUID: String], system: DistanceSystem, timeZone: TimeZone,
        locale: Locale = .current
    ) -> [PerformanceTestSeries] {
        var groups: [[Measured]] = []
        for test in measured.sorted(by: { $0.result.activityStart < $1.result.activityStart }) {
            let index = groups.firstIndex { group in
                guard let latest = group.last else { return false }
                return latest.courseID == test.courseID
                    && PerformanceTestLoader.isSameShape(latest.result, as: test.result)
            }
            if let index { groups[index].append(test) } else { groups.append([test]) }
        }
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale)
        style.timeZone = timeZone
        return groups.compactMap { group -> PerformanceTestSeries? in
            guard let first = group.first, let last = group.last else { return nil }
            let purpose = last.result.purpose
            let entries = group.indices.map { index in
                let test = group[index]
                let result = test.result
                let earlier = group[..<index].last { PerformanceTestLoader.isComparable($0.result, with: result) }
                let summary = PerformanceTestSummary.make(
                    result, earlier: earlier?.result, system: system, timeZone: timeZone, locale: locale)
                // The threshold test's figure is its heart rate, listed after the pace.
                let row = purpose == .lthrTest ? summary.rows.last : summary.rows.first
                var detail: [String] = []
                if let celsius = result.weather?.temperatureCelsius {
                    detail.append(Measurement(value: celsius, unit: UnitTemperature.celsius).formatted(
                        .measurement(width: .abbreviated, numberFormatStyle: .number.precision(.fractionLength(0)))
                            .locale(locale)))
                }
                if purpose != .lthrTest, let bpm = result.averageHeartRateBPM { detail.append("\(Int(bpm)) bpm") }
                let value: Double? = switch purpose {
                case .driftRun: result.driftPercent
                case .lthrTest: result.averageHeartRateBPM
                default: result.seconds
                }
                let first = result.isSnowTagged ? "First in snow" : "First one"
                return Entry(
                    id: result.activityID, planID: test.planID, date: result.activityStart,
                    dateText: result.activityStart.formatted(style), isSnow: result.isSnowTagged, value: value,
                    valueText: value == nil ? "–" : row?.value ?? "–",
                    // Without a figure the row is another one, whose change would be read as the figure's.
                    changeText: value == nil ? "" : earlier == nil ? first : row?.change ?? "",
                    detail: detail.joined(separator: " · "))
            }
            return PerformanceTestSeries(
                id: first.result.activityID, title: title(of: last, courseNames: courseNames),
                valueLabel: valueLabel(purpose), isLowerBetter: purpose != .lthrTest, entries: entries.reversed())
        }
        .sorted { ($0.entries.first?.date ?? .distantPast) > ($1.entries.first?.date ?? .distantPast) }
    }

    private static func title(of test: Measured, courseNames: [UUID: String]) -> String {
        var parts = [test.result.purpose.displayName]
        if test.result.purpose == .driftRun { parts[0] += " \(Int((test.result.seconds / 60).rounded())) min" }
        if let id = test.courseID { parts.append(courseNames[id] ?? "Course not on this device") }
        return parts.joined(separator: " · ")
    }

    private static func valueLabel(_ purpose: WorkoutPurpose) -> String {
        switch purpose {
        case .driftRun: "Heart rate drift"
        case .lthrTest: "Heart rate, last 20 minutes"
        default: "Time"
        }
    }
}
