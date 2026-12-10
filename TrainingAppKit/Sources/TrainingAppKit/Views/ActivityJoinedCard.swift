import SwiftUI
import TrainingCore

/// On a joined activity's screen, where the overlap card is: the parts it was made from, and Undo (IOS-121, MVP1-80).
struct ActivityJoinedCard: View {
    let components: [Activity]
    let timeZone: TimeZone
    let onUndo: () -> Void

    private var timeFormat: Date.FormatStyle {
        var format = Date.FormatStyle.dateTime.hour().minute()
        format.timeZone = timeZone
        return format
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text("Joined from \(components.count) parts").font(.headline)
                Spacer()
                Button("Undo", action: onUndo)
                    .buttonStyle(.bordered)
                    .accessibilityHint("Splits the activity into its parts again")
            }
            ForEach(components) { piece in
                LabeledContent(
                    piece.start.formatted(timeFormat),
                    value: Duration.seconds(piece.duration).formatted(.time(pattern: .hourMinuteSecond))
                )
                .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 4)
    }
}
