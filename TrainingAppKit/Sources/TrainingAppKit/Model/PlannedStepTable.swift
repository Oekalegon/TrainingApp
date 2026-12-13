import Foundation
import TrainingCore

/// The steps of a planned workout as the Planned Workout view's Steps card and its detail screen list them (IOS-167,
/// `docs/design/planned-workout-view.md`), with where each one lies on the workout's intensity profile.
struct PlannedStepTable: Equatable, Sendable {
    /// One step as a row.
    struct Row: Identifiable, Equatable, Sendable {
        /// The row's position in its list.
        let id: Int
        /// The step's role, e.g. "Work".
        let title: String
        /// For a repeated step: "× 5" in the card's compact rows, "2 of 5" in the detail's unfolded ones; `nil` for a
        /// step run once.
        let repeatText: String?
        /// What ends the step, e.g. "4:00", "400 m" or "Open".
        let goal: String
        /// What ends the step, which colours ``goal`` as the step cards do.
        let end: WorkoutStepCard.End
        /// The intensity the step aims for, e.g. "HR Zone 4"; `nil` without a target.
        let target: String?
        /// The SF Symbol for ``target``; `nil` without one.
        let targetSymbol: String?
        /// The step's level on the profile; `nil` when the workout has no profile (a sport other than running).
        let level: WorkoutIntensityLevel?
        /// The step's stretch of the profile's width, as parts of the whole (0 to 1). Only an unfolded row has one, and
        /// only for a step expected to take some time.
        let span: ClosedRange<Double>?
    }

    /// The card's rows: a step of a repeated block once, with how many times it repeats.
    let compactRows: [Row]
    /// The detail's rows: every step in the order it is run, repetitions unfolded.
    let rows: [Row]
    /// The workout's profile; `nil` for a sport other than running, or a workout without any time.
    let profile: IntensityProfile?

    /// The table of `workout`'s steps.
    ///
    /// - Parameters:
    ///   - workout: The planned workout.
    ///   - athlete: Times the steps and puts them at a level, as for the workout's card (IOS-106).
    ///   - distanceSystem: How distances are written.
    init(_ workout: StructuredWorkout, athlete: AthleteProfile, distanceSystem: DistanceSystem = .deviceDefault) {
        let cards = WorkoutBlockCard.cards(for: workout.blocks, distanceSystem: distanceSystem)
        let timed = IntensityProfile.plannedSteps(workout, athlete: athlete)
        // From the same steps, so the spans match the bars and the steps are timed once.
        profile = timed.flatMap(IntensityProfile.planned(from:))
        let total = timed?.reduce(0) { $0 + $1.seconds } ?? 0

        // A step's level is the same in every repetition: the first one's.
        var levels: [Int: WorkoutIntensityLevel] = [:]
        var compact: [Row] = []
        var unfolded: [Row] = []
        var unfoldedIndex = 0
        var elapsed: TimeInterval = 0
        for card in cards {
            let repetitions = max(card.repetitions, 0)
            for repetition in 0..<repetitions {
                for step in card.steps {
                    let timedStep = timed.flatMap { unfoldedIndex < $0.count ? $0[unfoldedIndex] : nil }
                    if levels[step.id] == nil { levels[step.id] = timedStep?.level }
                    var span: ClosedRange<Double>?
                    if let timedStep, timedStep.seconds > 0, total > 0 {
                        span = (elapsed / total)...((elapsed + timedStep.seconds) / total)
                        elapsed += timedStep.seconds
                    }
                    unfolded.append(Row(
                        id: unfolded.count, title: step.title,
                        repeatText: repetitions > 1 ? "\(repetition + 1) of \(repetitions)" : nil,
                        goal: step.detail, end: step.end, target: step.target, targetSymbol: step.targetSymbol,
                        level: timedStep?.level, span: span))
                    unfoldedIndex += 1
                }
            }
            // A block repeated 0 times is run not at all, so it isn't listed.
            guard repetitions > 0 else { continue }
            for step in card.steps {
                compact.append(Row(
                    id: compact.count, title: step.title, repeatText: repetitions > 1 ? "× \(repetitions)" : nil,
                    goal: step.detail, end: step.end, target: step.target, targetSymbol: step.targetSymbol, level: levels[step.id],
                    span: nil))
            }
        }
        compactRows = compact
        rows = unfolded
    }

    /// What VoiceOver reads for a row: the step, its repeat, what ends it and its target, e.g.
    /// "Work, 2 of 5, 4:00, HR Zone 4".
    static func spokenText(of row: Row) -> String {
        [row.title, row.repeatText.map(spokenRepeat), row.goal, row.target].compactMap { $0 }.joined(separator: ", ")
    }

    /// "× 5" read as "5 times"; "2 of 5" as it is.
    private static func spokenRepeat(_ text: String) -> String {
        text.hasPrefix("× ") ? "\(text.dropFirst(2)) times" : text
    }
}
