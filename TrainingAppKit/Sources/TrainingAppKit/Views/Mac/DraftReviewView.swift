#if os(macOS)
import SwiftUI

/// Over the planning window while Claude has drafted changes and the server is on (KIT-20).
struct DraftBanner: View {
    let session: PlanningSession

    @State private var showsReview = false

    var body: some View {
        // A stack, not a Group: the sheet needs a view that stays while there is no draft.
        VStack(spacing: 0) {
            if let review = session.draftReview {
                HStack {
                    Label(
                        review.newPlanName.map { "Claude has drafted a new plan, “\($0)”" }
                            ?? "Claude has drafted changes to your plan",
                        systemImage: "square.and.pencil")
                    Spacer()
                    Button("Review…") { showsReview = true }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
                .background(.bar)
            }
        }
        .sheet(isPresented: $showsReview) { DraftReviewView(session: session) }
    }
}

/// The draft against the current plan, with Approve and Discard.
private struct DraftReviewView: View {
    let session: PlanningSession

    @Environment(\.dismiss) private var dismiss
    @State private var errorMessage: String?
    @State private var isApproving = false
    @State private var asksDiscard = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let review = session.draftReview {
                header(review)
                Divider()
                List {
                    if !review.workouts.isEmpty {
                        Section("Workouts") { ForEach(review.workouts) { row($0) } }
                    }
                    if !review.cycles.isEmpty {
                        Section("Cycles") { ForEach(review.cycles) { row($0) } }
                    }
                }
                Divider()
                footer(review)
            } else {
                ContentUnavailableView("Nothing to Approve", systemImage: "checkmark.circle")
                    .frame(maxHeight: .infinity)
                HStack {
                    Spacer()
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                }
                .padding()
            }
        }
        .frame(width: 560, height: 520)
    }

    private func header(_ review: DraftReview) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            if let name = review.newPlanName {
                Text("New plan “\(name)”").font(.headline)
                Text(
                    "Approving makes it your current plan from today."
                        + (review.currentPlanName.map { " “\($0)” is kept." } ?? "")
                        + " Removed means it isn't in the new plan.")
            } else {
                Text(review.currentPlanName.map { "Changes to “\($0)”" } ?? "Changes to your plan").font(.headline)
                Text("Nothing changes until you approve.")
            }
        }
        .foregroundStyle(.primary)
        .padding()
    }

    private func row(_ row: DraftReview.Row) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Image(systemName: symbol(row.change))
                .foregroundStyle(tint(row.change))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.title).strikethrough(row.change == .removed)
                if let detail = row.detail {
                    // Never cut off: notes this replaces or removes must be read before approving.
                    Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(DraftReview.day(row.date, in: session.athleteTimeZone))
                Text(row.change.title).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func symbol(_ change: DraftReview.Change) -> String {
        switch change {
        case .added: "plus.circle.fill"
        case .changed: "arrow.triangle.2.circlepath.circle.fill"
        case .removed: "minus.circle.fill"
        }
    }

    private func tint(_ change: DraftReview.Change) -> Color {
        switch change {
        case .added: .green
        case .changed: .orange
        case .removed: .red
        }
    }

    private func footer(_ review: DraftReview) -> some View {
        VStack(alignment: .leading) {
            if let errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
            }
            HStack {
                Button("Discard…", role: .destructive) { asksDiscard = true }
                Spacer()
                Button("Later") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Approve") { approve(review.revision) }
                    .buttonStyle(.borderedProminent)
            }
            .disabled(isApproving)
        }
        .padding()
        .confirmationDialog("Discard Claude's draft?", isPresented: $asksDiscard) {
            Button("Discard", role: .destructive) {
                Task {
                    await session.discardDraft()
                    dismiss()
                }
            }
        }
    }

    private func approve(_ revision: Int) {
        isApproving = true
        errorMessage = nil
        Task {
            defer { isApproving = false }
            do {
                try await session.approveDraft(revision: revision)
                dismiss()
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
#endif
