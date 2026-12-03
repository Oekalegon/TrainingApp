#if os(macOS)
import SwiftUI

/// The popover on a workout in the calendar (MAC-101): what it is and how it stands.
struct PlanSummaryView: View {
    let viewModel: MonthCalendarViewModel
    let entry: MonthCalendarViewModel.Entry
    /// Opens the plan's window; `nil` for a workout without a plan.
    let onOpen: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(entry.title, systemImage: entry.symbolName).font(.headline)
            Text(entry.figures).foregroundStyle(.secondary)
            if let note = entry.status.note {
                Text(note).font(.callout.weight(.semibold))
            }
            if entry.status == .doneNotUploaded {
                Text("The figures are the plan's. The workout's own arrive with an upload from the iPhone.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if let onOpen {
                Button("Open", action: onOpen)
            }
        }
        .padding()
        .frame(width: 280, alignment: .leading)
    }
}
#endif
