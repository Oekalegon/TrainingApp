import Foundation
import TrainingCore

/// What a performance test's section says (TRN-64): the figures, what changed since the last comparable test, or why the
/// test couldn't be measured.
struct PerformanceTestSummary: Equatable {
    struct Row: Equatable, Identifiable {
        let label: String
        let value: String
        /// The change since the earlier test, such as "12 s faster"; `nil` without one to compare with.
        var change: String? = nil

        var id: String { label }
    }

    /// The test's name, such as "Climb Time Trial".
    let title: String
    let rows: [Row]
    /// What to know when reading the figures: what they are compared with, and whether they were estimated.
    let notes: [String]
    /// Why the test couldn't be measured and what to do, instead of figures.
    let failure: String?

    /// The figures of `result`, against `earlier`, the last comparable test.
    static func make(
        _ result: PerformanceTestResult, earlier: PerformanceTestResult?, system: DistanceSystem, timeZone: TimeZone,
        locale: Locale = .current
    ) -> PerformanceTestSummary {
        let pace = ActivityPaceMeasure(sport: .running, system: system)
        func paceRow() -> Row? {
            guard let pace, let perKilometer = result.secondsPerKilometer else { return nil }
            let change = earlier?.secondsPerKilometer.map {
                seconds(pace.value(secondsPerKilometer: perKilometer) - pace.value(secondsPerKilometer: $0), unit: "s\(pace.unitText)")
            }
            return Row(label: "Pace", value: pace.text(pace.value(secondsPerKilometer: perKilometer)), change: change)
        }
        func heartRateRow() -> Row? {
            guard let bpm = result.averageHeartRateBPM else { return nil }
            let change = earlier?.averageHeartRateBPM.map { previous -> String in
                let difference = Int((bpm - previous).rounded())
                return difference == 0 ? "same" : "\(difference > 0 ? "+" : "−")\(abs(difference)) bpm"
            }
            let label = result.purpose == .lthrTest ? "Heart Rate, Last 20 Minutes" : "Average Heart Rate"
            return Row(label: label, value: "\(Int(bpm)) bpm", change: change)
        }
        var rows: [Row?] = []
        switch result.purpose {
        case .climbTimeTrial, .timeTrial3K, .timeTrial5K:
            let change = earlier.map { seconds(result.seconds - $0.seconds, unit: "s") }
            rows = [Row(label: "Time", value: time(result.seconds), change: change)]
            if result.purpose != .climbTimeTrial { rows.append(paceRow()) }
            rows.append(heartRateRow())
            if result.purpose == .climbTimeTrial, let ascent = result.elevationAscendedMeters {
                rows.append(Row(label: "Climbed", value: WorkoutCardStyle.ascentText(meters: ascent, locale: locale)))
            }
        case .driftRun:
            if let drift = result.driftPercent {
                let change = earlier?.driftPercent.map { previous -> String in
                    let difference = drift - previous
                    guard abs(difference) >= 0.05 else { return "same" }
                    let points = abs(difference).formatted(.number.precision(.fractionLength(1)).locale(locale))
                    return "\(points) points \(difference < 0 ? "less" : "more")"
                }
                let value = (drift / 100).formatted(.percent.precision(.fractionLength(1)).locale(locale))
                rows = [Row(label: "Heart Rate Drift", value: value, change: change)]
            }
            rows += [paceRow(), heartRateRow()]
        case .lthrTest:
            rows = [paceRow(), heartRateRow()]
        case .general, .maxHRTest:
            break
        }

        var notes: [String] = []
        let snow = result.isSnowTagged ? " in snow" : ""
        if let earlier {
            var style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: locale)
            style.timeZone = timeZone
            notes.append("Compared with \(earlier.activityStart.formatted(style))\(snow).")
        } else {
            notes.append("No earlier test\(snow) on the same course to compare with.")
        }
        if result.isEstimated {
            notes.append("Estimated: the steps weren't recorded, so check the figures.")
        }
        return PerformanceTestSummary(
            title: result.purpose.displayName, rows: rows.compactMap { $0 }, notes: notes, failure: nil)
    }

    /// Why a test of `purpose` couldn't be measured.
    static func failure(_ error: FieldTestError, purpose: WorkoutPurpose) -> PerformanceTestSummary {
        let text: String
        switch (error, purpose) {
        case (.effortNotLocated, .climbTimeTrial):
            text = "The climb couldn't be found in this activity. Start the test from its scheduled workout on your "
                + "Watch, and press lap at the foot and at the top."
        case (.insufficientHeartRate, .driftRun), (.noHeartRate, .driftRun):
            text = "Heart rate was recorded for too little of the run to measure its drift. "
                + "Check that the watch sits snugly on your wrist next time."
        default:
            text = error.explanation
        }
        return PerformanceTestSummary(title: purpose.displayName, rows: [], notes: [], failure: text)
    }

    /// "12:05", or "1:02:05" from an hour on.
    private static func time(_ seconds: TimeInterval) -> String {
        let duration = Duration.seconds(seconds.rounded())
        return seconds < 3600
            ? duration.formatted(.time(pattern: .minuteSecond))
            : duration.formatted(.time(pattern: .hourMinuteSecond))
    }

    /// "12 s faster" for a negative difference in seconds, "slower" for a positive one.
    private static func seconds(_ difference: Double, unit: String) -> String {
        let whole = Int(difference.rounded())
        return whole == 0 ? "same" : "\(abs(whole)) \(unit) \(whole < 0 ? "faster" : "slower")"
    }
}
