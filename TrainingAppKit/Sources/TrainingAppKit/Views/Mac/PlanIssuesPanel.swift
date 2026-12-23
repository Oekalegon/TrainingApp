#if os(macOS)
import SwiftUI
import TrainingCore

/// The Issues side of the sidebar (MAC-109), like Xcode's issue navigator: the errors and warnings in what
/// is planned from today on. A click shows an issue's month and marks its days in the calendar.
struct PlanIssuesPanel: View {
    let viewModel: MonthCalendarViewModel

    var body: some View {
        Group {
            if let failure = viewModel.issueFailure {
                ContentUnavailableView("Not Checked", systemImage: "questionmark.circle", description: Text(failure))
            } else if let issues = viewModel.planIssues {
                if issues.isEmpty {
                    ContentUnavailableView(
                        "No Issues", systemImage: "checkmark.seal",
                        description: Text("Nothing from today to the last planned workout breaks a guardrail.")
                    )
                } else {
                    list
                }
            } else {
                ProgressView().accessibilityLabel("Checking the plan")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if viewModel.issueFailure == nil, let note = viewModel.issueNote {
                Label(note, systemImage: "icloud.and.arrow.up")
                    .appFont(.caption)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
        }
        .onDisappear { viewModel.clearShownIssue() }
    }

    private var list: some View {
        List(selection: selection) {
            section("Errors", viewModel.issueErrors)
            section("Warnings", viewModel.issueWarnings)
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
    }

    private var selection: Binding<PlanIssue.ID?> {
        Binding {
            viewModel.selectedIssueID
        } set: { id in
            guard let id else { return viewModel.clearShownIssue() }
            Task { await viewModel.show(issueID: id) }
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ issues: [PlanIssue]) -> some View {
        if !issues.isEmpty {
            Section {
                ForEach(issues) { row($0) }
            } header: {
                Text("\(title) (\(issues.count))")
                    .appFont(.title3.weight(.semibold))
                    .foregroundStyle(.primary)
                    .accessibilityAddTraits(.isHeader)
            }
        }
    }

    private func row(_ issue: PlanIssue) -> some View {
        let days = issue.days(calendar: viewModel.calendar)
        return Label {
            VStack(alignment: .leading, spacing: 1) {
                Text(days).fontWeight(.semibold)
                Text(issue.title)
                Text(issue.detail).appFont(.caption).foregroundStyle(.secondary)
            }
            // Wrapped, not cut off: a source list gives its rows one line.
            .lineLimit(3)
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: issue.severity.symbolName)
                .foregroundStyle(issue.severity.tintColor)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 2)
        .tag(issue.id)
        .help("\(issue.title), \(days): \(issue.detail)")
        .accessibilityElement(children: .combine)
        .accessibilityValue(issue.severity == .risk ? "Error" : "Warning")
    }
}

extension Severity {
    var symbolName: String {
        switch self {
        case .info: "info.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .risk: "exclamationmark.octagon.fill"
        }
    }
}
#endif
