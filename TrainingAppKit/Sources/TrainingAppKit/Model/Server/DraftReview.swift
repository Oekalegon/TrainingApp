#if os(macOS)
import Foundation
import TrainingCore
import TrainingTools

/// What the athlete sees before approving Claude's draft (KIT-20): how it differs from the current plan.
struct DraftReview: Equatable {
    enum Change: Equatable {
        case added, changed, removed

        var title: String {
            switch self {
            case .added: "Added"
            case .changed: "Changed"
            case .removed: "Removed"
            }
        }
    }

    struct Row: Identifiable, Equatable {
        let id: UUID
        let date: Date
        let change: Change
        let title: String
        /// What it was, for a changed one; the steps, for one with a workout Claude made; and added,
        /// changed or removed notes. A removed one has the notes that go with it.
        let detail: String?
    }

    /// The draft's revision these rows show: only that is approved.
    let revision: Int
    /// The name of the plan the draft would make current, `nil` when it edits the current one.
    let newPlanName: String?
    let currentPlanName: String?
    let workouts: [Row]
    let cycles: [Row]

    /// Whether there is anything to approve.
    let isEmpty: Bool

    /// - Parameters:
    ///   - diff: The draft against the committed plan.
    ///   - library: The draft's workouts, the committed ones and the new ones.
    ///   - currentPlanName: The active plan's name, if there is one.
    ///   - timeZone: The athlete's, which the days are written in.
    ///   - courseNames: The courses' names by id, for the courses and test segments the draft sets.
    init(
        diff: SandboxDiff, library: [StructuredWorkout], currentPlanName: String?, timeZone: TimeZone,
        courseNames: [UUID: String] = [:]
    ) {
        revision = diff.revision
        newPlanName = diff.newPlan?.name
        self.currentPlanName = currentPlanName
        isEmpty = diff.isEmpty
        let byID = Dictionary(library.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let made = Set(diff.workouts.added.map(\.id))
        func name(_ plan: PlannedActivity) -> String { byID[plan.workoutID]?.name ?? "Unknown workout" }
        func steps(_ plan: PlannedActivity) -> String? {
            made.contains(plan.workoutID) ? byID[plan.workoutID].map { "New workout: \(Self.summary($0))" } : nil
        }
        func load(_ value: Double?) -> String { value.map { "load \(Int($0.rounded()))" } ?? "estimated load" }
        // `nil` follows the workout's default, and ``PlannedActivity/noCourseID`` is none at all.
        func course(_ id: UUID?) -> String {
            guard let id else { return "the workout's default" }
            return id == PlannedActivity.noCourseID ? "none" : courseNames[id] ?? "an unknown course"
        }
        func courses(was old: PlannedActivity?, now new: PlannedActivity) -> [String?] {
            [("Course", old?.courseID, new.courseID), ("Test segment", old?.testSegmentID, new.testSegmentID)].map {
                label, before, after in
                guard before != after else { return nil }
                return "\(label): \(course(after))" + (old == nil ? "" : " (was \(course(before)))")
            }
        }
        func was(_ old: PlannedActivity, _ new: PlannedActivity) -> String? {
            var parts: [String] = []
            if old.date != new.date { parts.append("on \(Self.day(old.date, in: timeZone))") }
            if old.workoutID != new.workoutID { parts.append(name(old)) }
            if old.expectedLoadOverride != new.expectedLoadOverride { parts.append(load(old.expectedLoadOverride)) }
            let text = parts.isEmpty ? nil : "Was \(parts.joined(separator: ", "))"
            let workout = old.workoutID != new.workoutID ? steps(new) : nil
            return Self.lines([text, workout] + courses(was: old, now: new) + Self.notes(was: old.notes, now: new.notes))
        }

        var rows = diff.plans.added.map {
            Row(
                id: $0.id, date: $0.date, change: .added, title: name($0),
                detail: Self.lines([steps($0)] + courses(was: nil, now: $0) + Self.notes(was: nil, now: $0.notes)))
        }
        // A workout whose cycle alone differs looks the same to the athlete: new cycles change them all.
        rows += zip(diff.plans.previous, diff.plans.modified).compactMap { old, new in
            was(old, new).map { Row(id: new.id, date: new.date, change: .changed, title: name(new), detail: $0) }
        }
        rows += diff.plans.removed.map {
            Row(
                id: $0.id, date: $0.date, change: .removed, title: name($0),
                detail: Self.lines(Self.notes(goingWith: $0.notes)))
        }
        workouts = rows.sorted { ($0.date, $0.id.uuidString) < ($1.date, $1.id.uuidString) }

        func cycle(_ cycle: TrainingCycle, _ change: Change, notes: [String?] = []) -> Row {
            Row(
                id: cycle.id, date: cycle.dateRange.lowerBound, change: change, title: cycle.name,
                detail: Self.lines(["Until \(Self.day(cycle.dateRange.upperBound, in: timeZone))"] + notes))
        }
        let added = diff.cycles.added.map { cycle($0, .added, notes: Self.notes(was: nil, now: $0.notes)) }
        let changed = zip(diff.cycles.previous, diff.cycles.modified).map { old, new in
            cycle(new, .changed, notes: Self.notes(was: old.notes, now: new.notes))
        }
        let removed = diff.cycles.removed.map { cycle($0, .removed, notes: Self.notes(goingWith: $0.notes)) }
        cycles = (added + changed + removed)
            .sorted { ($0.date, $0.title) < ($1.date, $1.title) }
    }

    private static func lines(_ parts: [String?]) -> String? {
        let lines = parts.compactMap { $0 }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    /// What the review says about notes: the new ones, and what they replace, since the athlete may have written those.
    private static func notes(was old: String?, now new: String?) -> [String?] {
        guard old != new else { return [] }
        guard let new else { return old.map { ["Notes removed: \($0)"] } ?? [] }
        return ["Notes: \(new)", old.map { "Notes were: \($0)" }]
    }

    /// The notes of something removed: the athlete may have written them, and approving takes them out of the plan.
    private static func notes(goingWith old: String?) -> [String?] {
        [old.map { "Notes: \($0)" }]
    }

    /// A day as the review writes it, with its year when that isn't `today`'s.
    static func day(_ date: Date, in timeZone: TimeZone, today: Date = .now) -> String {
        var style = Date.FormatStyle.dateTime.weekday(.abbreviated).day().month(.abbreviated)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        if !calendar.isDate(date, equalTo: today, toGranularity: .year) { style = style.year() }
        style.timeZone = timeZone
        return date.formatted(style)
    }

    /// A workout's steps in a line, such as `10:00, 6 × (800 m Z4, 2:00), 10:00`.
    static func summary(_ workout: StructuredWorkout) -> String {
        workout.blocks.map { block in
            let steps = block.steps.map { step in
                [WorkoutBlockCard.goalText(step.goal), step.target.map { WorkoutBlockCard.targetText($0) }]
                    .compactMap { $0 }.joined(separator: " ")
            }.joined(separator: ", ")
            return block.repetitions > 1 ? "\(block.repetitions) × (\(steps))" : steps
        }.joined(separator: ", ")
    }
}
#endif
