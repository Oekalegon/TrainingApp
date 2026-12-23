import SwiftUI

/// Asks before a training plan is archived (APP-81), wherever Archive is offered: archiving the active
/// plan empties the calendar and the Watch of planned workouts, and one stray click is otherwise enough.
struct ArchivePlanConfirmation: ViewModifier {
    /// The plan whose archiving awaits confirmation.
    @Binding var pending: PlansViewModel.Entry?
    /// Archives the plan, once the athlete has confirmed.
    let archive: (PlansViewModel.Entry) async -> Void

    func body(content: Content) -> some View {
        content.confirmationDialog(
            "Archive “\(pending?.plan.name ?? "")”?",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            titleVisibility: .visible, presenting: pending
        ) { entry in
            Button("Archive Plan") { Task { await archive(entry) } }
        } message: { entry in
            Text(PlanText.archiveMessage(for: entry))
        }
    }
}
