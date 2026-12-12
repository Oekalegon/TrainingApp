import SwiftUI
import TrainingCore

/// On a joined activity's screen, after the planned workout card: the parts it was made from. Undoing the join is in the Edit
/// screen, which the card says (IOS-121, MVP1-80).
struct ActivityJoinedCard: View {
    let components: [Activity]
    let timeZone: TimeZone

    private var timeFormat: Date.FormatStyle {
        var format = Date.FormatStyle.dateTime.hour().minute()
        format.timeZone = timeZone
        return format
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Joined from \(components.count) parts").font(.headline)
            ForEach(components) { piece in
                LabeledContent(
                    piece.start.formatted(timeFormat),
                    value: Duration.seconds(piece.duration).formatted(.time(pattern: .hourMinuteSecond))
                )
                .foregroundStyle(.secondary)
            }
            Text("You can undo this in Edit.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}
