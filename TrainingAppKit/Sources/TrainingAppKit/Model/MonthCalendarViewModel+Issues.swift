import Foundation
import TrainingCore

extension MonthCalendarViewModel {
    /// The errors: injury risk, or a plan that breaks (``Severity/risk``).
    var issueErrors: [PlanIssue] { planIssues?.filter { $0.severity == .risk } ?? [] }

    /// What deserves a second look.
    var issueWarnings: [PlanIssue] { planIssues?.filter { $0.severity != .risk } ?? [] }

    /// "2 errors, 1 warning".
    var issueSummary: String {
        func count(_ number: Int, _ noun: String) -> String { "\(number) \(noun)\(number == 1 ? "" : "s")" }
        let parts = [
            issueErrors.isEmpty ? nil : count(issueErrors.count, "error"),
            issueWarnings.isEmpty ? nil : count(issueWarnings.count, "warning"),
        ]
        return parts.compactMap { $0 }.joined(separator: ", ")
    }

    /// Why the check may be off; `nil` when nothing is known to be missing.
    var issueNote: String? {
        guard issueNotUploadedCount > 0 else { return nil }
        let workouts = issueNotUploadedCount == 1 ? "1 workout" : "\(issueNotUploadedCount) workouts"
        return "\(workouts) not uploaded from your iPhone: this check may be off."
    }

    /// What the status bar says went wrong: also a failed check, since the days then have no icons, which
    /// would read as nothing being wrong, and the Issues side may not be in view.
    var statusError: String? { errorMessage ?? issueFailure }

    /// Checks what is planned again. A check overtaken by a later one is dropped.
    func reloadIssues(asOf today: Date = .now) async {
        issueGeneration += 1
        let generation = issueGeneration
        do {
            let found = try await PlanIssueFinder(model: model).check(asOf: today)
            guard generation == issueGeneration else { return }
            planIssues = found.issues
            issueNotUploadedCount = found.notUploadedCount
            issueFailure = nil
            // The marks of an issue that is gone don't come back with a later one.
            if !found.issues.contains(where: { $0.id == selectedIssueID }) { selectedIssueID = nil }
        } catch {
            // A check given up, as when the calendar closes or reloads, says nothing about the plan.
            guard generation == issueGeneration, !(error is CancellationError) else { return }
            planIssues = nil
            selectedIssueID = nil
            issueFailure = "The plan couldn't be checked: \(error.localizedDescription)"
        }
    }

    /// Marks the issue's days in the calendar. When none of them is in view, shows the month it starts in.
    func show(issueID: PlanIssue.ID, asOf today: Date = .now) async {
        guard let issue = planIssues?.first(where: { $0.id == issueID }) else { return }
        selectedIssueID = issueID
        // Days of the neighbouring months that fill the grid are in view too.
        let grid = gridRange()
        if issue.lastDay < grid.lowerBound || issue.firstDay >= grid.upperBound {
            await showMonth(containing: issue.firstDay, asOf: today)
        }
    }

    /// Takes the marks out of the calendar.
    func clearShownIssue() {
        selectedIssueID = nil
    }

    /// How a day of the calendar is marked for the issue picked in the sidebar; `nil` for no mark.
    func issueMark(on date: Date) -> Severity? {
        guard let issue = shownIssue, issue.covers(date, calendar: calendar) else { return nil }
        return issue.severity
    }

    /// The issue picked in the sidebar.
    var shownIssue: PlanIssue? {
        guard let selectedIssueID else { return nil }
        return planIssues?.first { $0.id == selectedIssueID }
    }
}
