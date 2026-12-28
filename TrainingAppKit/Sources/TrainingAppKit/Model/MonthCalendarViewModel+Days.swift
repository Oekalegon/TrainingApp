import Foundation
import TrainingCore

/// Selecting days in the Mac calendar, and what is marked on its days and in the graphs above it (MAC-111).
///
/// Days are selected instead of a workout, race, goal, plan or cycle, never together with one: the Delete
/// key and the inspector then always mean one thing. A selected meso- or micro-cycle has its days shown as
/// selected too, in the calendar and the graphs. The issue picked in the sidebar is marked besides either
/// of them. A selected workout has a dot on its day in each graph.
extension MonthCalendarViewModel {
    /// How a click changes the selected days.
    enum DaySelectionMode {
        /// A plain click: only the clicked days.
        case replace
        /// With Shift: everything from the days clicked before to these.
        case extend
        /// With Command: adds the days, or takes them out when all of them are selected.
        case toggle
    }

    /// The first and last day of a run of selected days, or of the days of the issue picked in the sidebar.
    struct DayMark: Equatable, Sendable, Identifiable {
        enum Kind: Hashable, Sendable {
            case selection
            case issue(Severity)
        }

        let kind: Kind
        let days: ClosedRange<Date>

        struct ID: Hashable {
            let kind: Kind
            let firstDay: Date
        }

        var id: ID { ID(kind: kind, firstDay: days.lowerBound) }

        /// The stretch of a graph's x-axis the days take: half a day around each, where its bar and points are.
        var span: ClosedRange<Date> {
            days.lowerBound.addingTimeInterval(-43_200)...days.upperBound.addingTimeInterval(43_200)
        }
    }

    /// What a day of the calendar says about what is wrong on it.
    struct DayIssues: Equatable, Sendable {
        /// An error when any of them is one.
        let severity: Severity
        /// One line for each, errors first.
        let lines: [String]
        /// Why the check may be off, as under the Issues side's list.
        let note: String?

        var description: String { (lines + [note].compactMap { $0 }).joined(separator: "\n") }
    }

    /// Where the selected workout's day is on each graph. A figure the graphs don't have for that day is `nil`.
    struct WorkoutDot: Equatable, Sendable {
        let day: Date
        var form: Double?
        var monotony: Double?
        /// The top of the day's bar, which holds all of its workouts: performed for a done one, planned for
        /// one to come.
        var load: Double?
        var fitness: Double?
        var fatigue: Double?
    }

    // MARK: - Selecting days

    /// Selects `days` in a row, a clicked day or week, and takes any other selection away. Shift and
    /// Command go on from the days of a selected cycle, as from selected days.
    func select(days: [Date], mode: DaySelectionMode = .replace) {
        let calendar = self.calendar
        let clicked = days.map { calendar.startOfDay(for: $0) }.sorted()
        guard let first = clicked.first, let last = clicked.last else { return }
        var selected = selectedDays
        var anchor = dayAnchor
        if mode != .replace, let cycle = selectedCycleDays {
            selected = Set(Self.days(from: cycle.lowerBound, through: cycle.upperBound, calendar: calendar))
            anchor = cycle
        }
        switch mode {
        case .extend where anchor != nil:
            let from = min(anchor?.lowerBound ?? first, first)
            let through = max(anchor?.upperBound ?? last, last)
            selected = Set(Self.days(from: from, through: through, calendar: calendar))
        case .replace, .extend:
            selected = Set(clicked)
            anchor = first...last
        case .toggle:
            if selected.isSuperset(of: clicked) {
                selected.subtract(clicked)
            } else {
                selected.formUnion(clicked)
            }
            anchor = selected.isEmpty ? nil : first...last
        }
        deselect()
        selectedDays = selected
        dayAnchor = anchor
    }

    /// The first and last day of the cycle selected for the inspector.
    var selectedCycleDays: ClosedRange<Date>? {
        guard let id = selectedCycleID,
              let cycle = seasonCycles.first(where: { $0.id == id }) ?? model.cycles.first(where: { $0.id == id })
        else { return nil }
        let calendar = self.calendar
        let first = calendar.startOfDay(for: cycle.dateRange.lowerBound)
        return first...calendar.startOfDay(for: cycle.dateRange.upperBound)
    }

    /// Whether `day` is shown as selected: one of the selected days, or of the selected cycle.
    func isSelected(day: Date) -> Bool {
        let start = calendar.startOfDay(for: day)
        return selectedDays.contains(start) || selectedCycleDays?.contains(start) == true
    }

    /// Whether every day of `week` is selected.
    func isSelected(_ week: Week) -> Bool {
        week.days.allSatisfy { isSelected(day: $0.date) }
    }

    /// What a click on a week's totals does, naming the week: "Select the week of 13 November".
    func selectionHint(for week: Week, locale: Locale = .current) -> String {
        guard let first = week.days.first?.date else { return "Select this week" }
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        return "Select the week of \(first.formatted(style.day().month(.wide)))"
    }

    // MARK: - Marks

    /// What to mark in a graph over `range`: the selected days, a mark for each run of them, or the days of
    /// the selected cycle, and the days of the issue picked in the sidebar, which is drawn over them. Cut off
    /// at the ends of `range`.
    func dayMarks(in range: ClosedRange<Date>) -> [DayMark] {
        let calendar = self.calendar
        let first = calendar.startOfDay(for: range.lowerBound)
        let last = calendar.startOfDay(for: range.upperBound)
        var runs: [ClosedRange<Date>] = []
        for day in selectedDays.filter({ $0 >= first && $0 <= last }).sorted() {
            if let run = runs.last, calendar.date(byAdding: .day, value: 1, to: run.upperBound) == day {
                runs[runs.count - 1] = run.lowerBound...day
            } else {
                runs.append(day...day)
            }
        }
        // Never together with selected days.
        if let cycle = selectedCycleDays {
            let from = max(cycle.lowerBound, first)
            let through = min(cycle.upperBound, last)
            if from <= through { runs.append(from...through) }
        }
        var marks = runs.map { DayMark(kind: .selection, days: $0) }
        if let issue = shownIssue {
            let from = max(calendar.startOfDay(for: issue.firstDay), first)
            let through = min(calendar.startOfDay(for: issue.lastDay), last)
            if from <= through { marks.append(DayMark(kind: .issue(issue.severity), days: from...through)) }
        }
        return marks
    }

    /// The dots of the workout selected in the calendar, which the inspector shows; `nil` without one, or
    /// when its day isn't in `graph` or in the weeks shown, as after going to another month: the inspector
    /// doesn't show it then either.
    func workoutDot(in graph: FitnessGraph) -> WorkoutDot? {
        guard let id = selectedEntryID else { return nil }
        let calendar = self.calendar
        // As the calendar shows it: a plan whose workout is here is on the day that was done.
        let plan = plan(id: id)
        let activity = model.activities.first { $0.id == (plan?.completedActivityID ?? id) }
        guard let date = activity?.start ?? plan?.date else { return nil }
        let day = calendar.startOfDay(for: date)
        guard graph.days.contains(day), gridRange().contains(day) else { return nil }
        // Done but not uploaded: its load is in neither bar.
        let bars = activity != nil ? graph.loads.actual : plan?.completedActivityID == nil ? graph.loads.planned : []
        let metrics = graph.metrics.first { calendar.isDate($0.day, inSameDayAs: day) }
        return WorkoutDot(
            day: day, form: metrics?.tsb,
            monotony: metrics.flatMap { $0.monotony.isFinite ? $0.monotony : nil },
            load: bars.first { calendar.isDate($0.day, inSameDayAs: day) }?.load,
            fitness: metrics?.ctl, fatigue: metrics?.atl
        )
    }

    /// The errors and warnings on `date`, whichever side of the sidebar is shown; `nil` without any, and
    /// before the first check.
    func dayIssues(on date: Date) -> DayIssues? {
        let calendar = self.calendar
        let found = (issueErrors + issueWarnings).filter { $0.covers(date, calendar: calendar) }
        guard !found.isEmpty else { return nil }
        let rated = found.map { (issue: $0, severity: $0.severity(on: date, calendar: calendar)) }
        let errorsFirst = rated.filter { $0.severity == .risk } + rated.filter { $0.severity != .risk }
        return DayIssues(
            severity: rated.contains { $0.severity == .risk } ? .risk : .warning,
            lines: errorsFirst.map { issue, severity in
                let kind = severity == .risk ? "Error" : "Warning"
                return "\(kind): \(issue.title), \(issue.days(calendar: calendar)) (\(issue.detail))"
            },
            note: issueNote
        )
    }

    private static func days(from first: Date, through last: Date, calendar: Calendar) -> [Date] {
        var days: [Date] = []
        var day = first
        while day <= last {
            days.append(day)
            guard let next = calendar.date(byAdding: .day, value: 1, to: day), next > day else { break }
            day = next
        }
        return days
    }
}
