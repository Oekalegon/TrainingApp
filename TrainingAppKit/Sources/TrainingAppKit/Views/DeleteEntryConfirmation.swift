import SwiftUI

/// Asks before an entry of a zone screen's history is deleted (APP-81): a swipe alone removed it, and
/// nothing brings it back. An alert, for the reason ``ArchivePlanConfirmation`` is one.
struct DeleteEntryConfirmation<Entry: Sendable>: ViewModifier {
    /// The entry whose deletion awaits confirmation.
    @Binding var pending: Entry?
    /// What is said about the entry before it goes.
    let message: (Entry) -> String
    /// Deletes the entry, once the athlete has confirmed.
    let delete: (Entry) async -> Void

    func body(content: Content) -> some View {
        content.alert(
            "Delete this entry?",
            isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }),
            presenting: pending
        ) { entry in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) { Task { await delete(entry) } }
        } message: { entry in
            Text(message(entry))
        }
    }
}
