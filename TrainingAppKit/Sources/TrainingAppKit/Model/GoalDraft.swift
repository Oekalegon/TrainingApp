import Foundation
import TrainingCore

/// A goal's fields in the Mac inspector (MAC-105).
struct GoalDraft: RecordDraft {
    /// The shape of ``GoalTarget``.
    enum Kind: String, CaseIterable, Identifiable {
        case freeText, time, volume
        var id: String { rawValue }

        var title: String {
            switch self {
            case .freeText: "In Your Own Words"
            case .time: "A Time over a Distance"
            case .volume: "An Amount per Period"
            }
        }
    }

    var name: String
    var notes: String
    var kind: Kind
    var timeSport: Sport
    /// In kilometres or miles, by ``distanceSystem``.
    var distanceText: String
    /// "19:30" or "3:05:00".
    var timeText: String
    /// `nil` for all sports together.
    var volumeSport: Sport?
    var measure: GoalMeasure
    var period: GoalPeriod
    /// In kilometres or miles for a distance, in hours for a duration.
    var amountText: String

    let distanceSystem: DistanceSystem

    init(_ goal: Goal, distanceSystem: DistanceSystem = .deviceDefault) {
        self.distanceSystem = distanceSystem
        name = goal.name
        notes = goal.notes ?? ""
        kind = .freeText
        timeSport = .running
        distanceText = ""
        timeText = ""
        volumeSport = .running
        measure = .distanceMeters
        period = .year
        amountText = ""
        switch goal.target {
        case .time(let sport, let meters, let seconds):
            kind = .time
            timeSport = sport
            distanceText = RaceGoalText.text(of: meters / RaceGoalText.metersPerUnit(distanceSystem))
            timeText = RaceGoalText.time(seconds)
        case .volume(let sport, let measure, let amount, let per):
            kind = .volume
            volumeSport = sport
            self.measure = measure
            period = per
            amountText = RaceGoalText.text(of: amount / Self.unit(of: measure, distanceSystem))
        case .freeText:
            break
        }
    }

    /// Meters or seconds in one of what ``amountText`` counts.
    private static func unit(of measure: GoalMeasure, _ system: DistanceSystem) -> Double {
        measure == .distanceMeters ? RaceGoalText.metersPerUnit(system) : 3600
    }

    var amountUnit: String {
        measure == .distanceMeters ? RaceGoalText.distanceUnit(distanceSystem) : "hours"
    }

    func applied(to record: Goal, asOf today: Date) -> (record: Goal, problems: [String]) {
        let original = GoalDraft(record, distanceSystem: distanceSystem)
        var goal = record
        var problems: [String] = []

        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            problems.append("A goal needs a name.")
        } else if name != original.name {
            goal.name = trimmed
        }

        if notes != original.notes {
            let text = notes.trimmingCharacters(in: .whitespacesAndNewlines)
            goal.notes = text.isEmpty ? nil : text
        }

        switch kind {
        case .freeText:
            goal.target = .freeText
        case .time:
            guard original.kind != .time || timeSport != original.timeSport || distanceText != original.distanceText
                || timeText != original.timeText else { break }
            let distance = RaceGoalText.number(distanceText).map { $0 * RaceGoalText.metersPerUnit(distanceSystem) }
            // An untouched distance keeps its exact meters.
            let meters: Double? = if case .time(_, let stored, _) = record.target, distanceText == original.distanceText {
                stored
            } else {
                distance
            }
            if let meters, meters > 0, meters <= RaceDistancePreset.maximumMeters,
               let seconds = RaceGoalText.seconds(timeText) {
                goal.target = .time(sport: timeSport, distanceMeters: meters, seconds: seconds)
            } else {
                problems.append(
                    "Enter a distance in \(RaceGoalText.distanceUnit(distanceSystem)) and a time as minutes:seconds."
                )
            }
        case .volume:
            guard original.kind != .volume || volumeSport != original.volumeSport || measure != original.measure
                || period != original.period || amountText != original.amountText else { break }
            let typed = RaceGoalText.number(amountText).map { $0 * Self.unit(of: measure, distanceSystem) }
            let amount: Double? = if case .volume(_, measure, let stored, _) = record.target,
                                     amountText == original.amountText {
                stored
            } else {
                typed
            }
            if let amount, amount > 0, amount.isFinite {
                goal.target = .volume(sport: volumeSport, measure: measure, amount: amount, per: period)
            } else {
                problems.append("Enter the amount in \(amountUnit).")
            }
        }
        return (goal, problems)
    }
}

extension GoalPeriod {
    var title: String {
        switch self {
        case .week: "Week"
        case .month: "Month"
        case .year: "Year"
        }
    }
}

extension Goal {
    /// What the goal asks for, in a line: "5 km in 20:00 or faster, running".
    func summary(distanceSystem: DistanceSystem = .deviceDefault) -> String {
        let unit = RaceGoalText.distanceUnit(distanceSystem)
        let perUnit = RaceGoalText.metersPerUnit(distanceSystem)
        switch target {
        case .time(let sport, let meters, let seconds):
            return "\(sport.displayName): \(RaceGoalText.text(of: meters / perUnit)) \(unit) in \(RaceGoalText.time(seconds))"
        case .volume(let sport, let measure, let amount, let per):
            let figure = measure == .distanceMeters
                ? "\(RaceGoalText.text(of: amount / perUnit)) \(unit)" : "\(RaceGoalText.text(of: amount / 3600)) hours"
            return "\(sport?.displayName ?? "All sports"): \(figure) per \(per.title.lowercased())"
        case .freeText:
            return notes ?? ""
        }
    }
}
