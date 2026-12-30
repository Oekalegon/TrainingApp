import Foundation
import TrainingCore

/// A race's fields in the Mac inspector (MAC-105).
struct RaceDraft: RecordDraft {
    /// What kind of target the race-day work is aimed at; see ``SpecificPhaseTarget``.
    enum TargetKind: String, CaseIterable, Identifiable {
        case none, pace, heartRate, effort, predicted
        var id: String { rawValue }

        var title: String {
            switch self {
            case .none: "None"
            case .pace: "Pace"
            case .heartRate: "Heart Rate"
            case .effort: "Effort"
            case .predicted: "Predicted from Fitness"
            }
        }
    }

    var name: String
    var date: Date
    var priority: RacePriority
    var distancePreset: RaceDistancePreset
    var customDistanceText: String
    var targetKind: TargetKind
    /// Per kilometre or mile, by ``distanceSystem``: "4:15".
    var paceText: String
    var lowerHeartRateText: String
    /// Empty for a single heart rate.
    var upperHeartRateText: String
    /// Borg CR10, 1 to 10.
    var effort: Int
    /// Empty to have the load estimated.
    var loadText: String
    /// The race's course (IOS-159); the race-day planned workout shows it when it has none of its own.
    var courseID: UUID?
    /// Whether the race is on trails or in the mountains (TRN-59).
    var isTrail: Bool

    let calendar: Calendar
    let distanceSystem: DistanceSystem

    init(_ race: Race, calendar: Calendar, distanceSystem: DistanceSystem = .deviceDefault) {
        self.calendar = calendar
        self.distanceSystem = distanceSystem
        name = race.name
        courseID = race.courseID
        isTrail = race.isTrail
        date = race.date
        priority = race.priority
        let preset = RaceDistancePreset.matching(meters: race.distanceMeters)
        distancePreset = preset
        customDistanceText = preset == .custom
            ? RaceGoalText.text(of: race.distanceMeters / RaceGoalText.metersPerUnit(distanceSystem)) : ""
        var kind = TargetKind.none
        var pace = ""
        var lower = ""
        var upper = ""
        var rating = 7
        switch race.specificPhaseTarget {
        case .pace(let seconds):
            kind = .pace
            pace = RaceGoalText.time(seconds * RaceGoalText.metersPerUnit(distanceSystem) / 1000)
        case .heartRate(let range):
            kind = .heartRate
            lower = RaceGoalText.text(of: range.lowerBound)
            upper = range.upperBound > range.lowerBound ? RaceGoalText.text(of: range.upperBound) : ""
        case .perceivedEffort(let value):
            kind = .effort
            rating = value
        case .predictedFromFitness:
            kind = .predicted
        case nil:
            break
        }
        targetKind = kind
        paceText = pace
        lowerHeartRateText = lower
        upperHeartRateText = upper
        effort = rating
        loadText = race.expectedLoadOverride.map { RaceGoalText.text(of: $0) } ?? ""
    }

    func applied(to record: Race, asOf today: Date) -> (record: Race, problems: [String]) {
        // The record as it would be written out: a field that reads the same wasn't touched.
        let original = RaceDraft(record, calendar: calendar, distanceSystem: distanceSystem)
        var race = record
        var problems: [String] = []

        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            problems.append("A race needs a name.")
        } else if name != original.name {
            race.name = trimmed
        }

        if !calendar.isDate(date, inSameDayAs: record.date) {
            if calendar.startOfDay(for: date) < calendar.startOfDay(for: today) {
                problems.append("A race can't be moved to a day that has passed.")
            } else {
                race.date = calendar.startOfDay(for: date)
            }
        }

        race.priority = priority
        race.courseID = courseID
        race.isTrail = isTrail

        if distancePreset != original.distancePreset || customDistanceText != original.customDistanceText {
            if let meters = distancePreset.meters {
                race.distanceMeters = meters
            } else if let meters = RaceDistancePreset.meters(fromCustomText: customDistanceText, system: distanceSystem) {
                race.distanceMeters = meters
            } else {
                problems.append("Enter the distance in \(RaceGoalText.distanceUnit(distanceSystem)).")
            }
        }

        if targetChanged(from: original) {
            switch typedTarget {
            case .success(let target): race.specificPhaseTarget = target
            case .failure(let problem): problems.append(problem.message)
            }
        }

        if loadText != original.loadText {
            if loadText.trimmingCharacters(in: .whitespaces).isEmpty {
                race.expectedLoadOverride = nil
            } else if let load = RaceGoalText.number(loadText) {
                race.expectedLoadOverride = load
            } else {
                problems.append("Enter the load as a number, or leave it empty to have it estimated.")
            }
        }
        return (race, problems)
    }

    private func targetChanged(from original: RaceDraft) -> Bool {
        guard targetKind == original.targetKind else { return true }
        return switch targetKind {
        case .none, .predicted: false
        case .pace: paceText != original.paceText
        case .heartRate:
            lowerHeartRateText != original.lowerHeartRateText || upperHeartRateText != original.upperHeartRateText
        case .effort: effort != original.effort
        }
    }

    private struct Problem: Error {
        let message: String
    }

    private var typedTarget: Result<SpecificPhaseTarget?, Problem> {
        switch targetKind {
        case .none:
            return .success(nil)
        case .predicted:
            return .success(.predictedFromFitness)
        case .effort:
            return .success(.perceivedEffort(effort))
        case .pace:
            let unit = RaceGoalText.distanceUnit(distanceSystem)
            // A pace is written with its seconds: a bare number is too easily meant otherwise.
            guard paceText.contains(":"), let seconds = RaceGoalText.seconds(paceText) else {
                return .failure(Problem(message: "Enter the race pace as minutes:seconds per \(unit)."))
            }
            return .success(.pace(secondsPerKilometer: seconds * 1000 / RaceGoalText.metersPerUnit(distanceSystem)))
        case .heartRate:
            let failure = Result<SpecificPhaseTarget?, Problem>.failure(
                Problem(message: "Enter the race heart rate in beats per minute, lowest first.")
            )
            guard let lower = RaceGoalText.number(lowerHeartRateText), (30...250).contains(lower) else { return failure }
            if upperHeartRateText.trimmingCharacters(in: .whitespaces).isEmpty {
                return .success(.heartRate(beatsPerMinute: lower...lower))
            }
            guard let upper = RaceGoalText.number(upperHeartRateText), (lower...250).contains(upper) else { return failure }
            return .success(.heartRate(beatsPerMinute: lower...upper))
        }
    }
}
