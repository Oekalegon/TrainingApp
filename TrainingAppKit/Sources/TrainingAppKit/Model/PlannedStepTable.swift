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
        /// For a repeated step in the detail's unfolded rows: "2 of 5"; `nil` for a step run once, and in the card's
        /// rows, whose group says how often its steps repeat.
        let repeatText: String?
        /// What ends the step, e.g. "4:00", "400 m" or "Open".
        let goal: String
        /// What ends the step, which colours ``goal`` as the step cards do.
        let end: WorkoutStepCard.End
        /// The intensity the step aims for, e.g. "HR Zone 4"; `nil` without a target.
        let target: String?
        /// The SF Symbol for ``target``; `nil` without one.
        let targetSymbol: String?
        /// The step's zone on the profile; `nil` when the workout has no profile (a sport other than running).
        let zone: HeartRateZone?
        /// The step's stretch of the profile's width, as parts of the whole (0 to 1). Only an unfolded row has one, and
        /// only for a step expected to take some time.
        let span: ClosedRange<Double>?
    }

    /// The steps of one block in the card: run once, or repeated under a "Repeats × 5" header.
    struct Group: Identifiable, Equatable, Sendable {
        /// The group's position in the card.
        let id: Int
        /// How many times the steps are run; more than 1 for a repeated block.
        let repetitions: Int
        let rows: [Row]

        var isRepeated: Bool { repetitions > 1 }
        /// The header of a repeated block, e.g. "Repeats × 5"; `nil` for a block run once.
        var headerText: String? { isRepeated ? "Repeats × \(repetitions)" : nil }
        /// What VoiceOver reads for the header, e.g. "Repeats 5 times".
        var spokenHeader: String? { isRepeated ? "Repeats \(repetitions) times" : nil }
    }

    /// The card's steps by block: a repeated block's steps once, under how many times they repeat (IOS-173).
    let groups: [Group]
    /// The card's rows, in its groups' order.
    var compactRows: [Row] { groups.flatMap(\.rows) }
    /// The detail's rows: every step in the order it is run, repetitions unfolded.
    let rows: [Row]
    /// The workout's profile; `nil` for a sport other than running, or a workout without any time.
    let profile: IntensityProfile?

    /// The table of `workout`'s steps.
    ///
    /// - Parameters:
    ///   - workout: The planned workout.
    ///   - athlete: Times the steps and puts them in a zone, as for the workout's card (IOS-106).
    ///   - distanceSystem: How distances are written.
    init(_ workout: StructuredWorkout, athlete: AthleteProfile, distanceSystem: DistanceSystem = .deviceDefault) {
        let cards = WorkoutBlockCard.cards(for: workout.blocks, distanceSystem: distanceSystem)
        let timed = IntensityProfile.plannedSteps(workout, athlete: athlete)
        // From the same steps, so the spans match the bars and the steps are timed once.
        profile = timed.flatMap(IntensityProfile.planned(from:))
        let total = timed?.reduce(0) { $0 + $1.seconds } ?? 0

        // A step's zone is the same in every repetition: the first one's.
        var zones: [Int: HeartRateZone] = [:]
        var groups: [Group] = []
        var compactCount = 0
        var unfolded: [Row] = []
        var unfoldedIndex = 0
        var elapsed: TimeInterval = 0
        for card in cards {
            let repetitions = max(card.repetitions, 0)
            for repetition in 0..<repetitions {
                for step in card.steps {
                    let timedStep = timed.flatMap { unfoldedIndex < $0.count ? $0[unfoldedIndex] : nil }
                    if zones[step.id] == nil { zones[step.id] = timedStep?.zone }
                    var span: ClosedRange<Double>?
                    if let timedStep, timedStep.seconds > 0, total > 0 {
                        span = (elapsed / total)...((elapsed + timedStep.seconds) / total)
                        elapsed += timedStep.seconds
                    }
                    unfolded.append(Row(
                        id: unfolded.count, title: step.title,
                        repeatText: repetitions > 1 ? "\(repetition + 1) of \(repetitions)" : nil,
                        goal: step.detail, end: step.end, target: step.target, targetSymbol: step.targetSymbol,
                        zone: timedStep?.zone, span: span))
                    unfoldedIndex += 1
                }
            }
            // A block repeated 0 times is run not at all, so it isn't listed.
            guard repetitions > 0 else { continue }
            let rows = card.steps.enumerated().map { offset, step in
                Row(
                    id: compactCount + offset, title: step.title, repeatText: nil, goal: step.detail, end: step.end,
                    target: step.target, targetSymbol: step.targetSymbol, zone: zones[step.id], span: nil)
            }
            compactCount += rows.count
            groups.append(Group(id: groups.count, repetitions: repetitions, rows: rows))
        }
        self.groups = groups
        rows = unfolded
    }

    /// What VoiceOver reads for a row: the step, its repeat, what ends it and its target, e.g.
    /// "Work, 2 of 5, 4:00, HR Zone 4".
    static func spokenText(of row: Row) -> String {
        [row.title, row.repeatText, row.goal, row.target].compactMap { $0 }.joined(separator: ", ")
    }
}
