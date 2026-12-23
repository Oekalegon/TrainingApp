import SwiftUI

/// The Delete of a row's swipe actions where an alert asks first. It is red by tint, not by role: a
/// swipe button with the destructive role takes its row away before the alert is answered, and Cancel
/// doesn't bring it back (APP-81). A delete that doesn't ask keeps the role.
struct AskingDeleteButton: View {
    /// Asks: it deletes nothing itself.
    let ask: () -> Void

    var body: some View {
        Button("Delete", systemImage: "trash", action: ask)
            .tint(.red)
    }
}
