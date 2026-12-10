import SwiftUI
import TrainingCore

/// The yellow card under an activity's header while it overlaps another (IOS-121, MVP1-63): what is wrong, the buttons
/// that resolve it, and a Dismiss button that hides the warning for good.
struct ActivityOverlapCard: View {
    /// The activity whose screen this card is on, as distinct from `context.otherActivity`, the other side of the pair.
    let thisActivity: Activity
    let context: OverlapContext
    let timeZone: TimeZone
    /// Called with the id of the activity the athlete picked to delete.
    let onResolve: (UUID) -> Void
    /// Called when the athlete accepts a ``OverlapRecommendation/join``.
    let onJoin: () -> Void
    let onDismiss: () -> Void

    /// "Cycling at 14:32": the other side of the pair.
    private var other: Text {
        var format = Date.FormatStyle.dateTime.hour().minute()
        format.timeZone = timeZone
        return Text("\(context.otherActivityTitle) at \(Text(context.otherActivity.start, format: format))")
    }

    private var message: Text {
        switch context.recommendation {
        case .duplicate: Text("This looks like a duplicate of \(other).")
        case .merge: Text("This overlaps \(other), but the data differs. Pick which one to keep.")
        case .conflict: Text("This overlaps \(other). They likely describe the same session; pick which one happened.")
        case .join: Text("This and \(other) look like one session that was recorded in two parts.")
        case .possibleMultisport:
            Text("This is close to \(other), likely a separate leg of the same multisport session. No action needed.")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Overlap").font(.title2.weight(.bold)).accessibilityAddTraits(.isHeader)
            message
            // Dismiss sits at the bottom right: beside the actions, or under them where there is no room.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom) {
                    actions
                    Spacer()
                    dismissButton
                }
                VStack(alignment: .leading, spacing: 8) {
                    actions
                    dismissButton.frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .buttonStyle(.bordered)
        }
        .foregroundStyle(.black)
        .tint(.black)
        .padding(.vertical, 4)
    }

    private var dismissButton: some View {
        Button("Dismiss", action: onDismiss).accessibilityLabel("Dismiss Overlap Warning")
    }

    @ViewBuilder
    private var actions: some View {
        switch context.recommendation {
        case .duplicate(_, let remove):
            // `remove` names the right side whichever of the two this screen shows.
            Button("Remove Duplicate") { onResolve(remove) }
        case .merge, .conflict:
            ActivityFigures {
                Button("Keep This, Delete Other") { onResolve(context.otherActivity.id) }
                Button("Keep Other, Delete This") { onResolve(thisActivity.id) }
            }
        case .join:
            Button("Join into One Activity", action: onJoin)
        case .possibleMultisport:
            EmptyView()
        }
    }
}
