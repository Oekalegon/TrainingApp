import SwiftUI
import TrainingCore

/// The best efforts graph in the activity's Pace section (IOS-140): a row per standard distance the run holds, with a bar
/// that ends in an arrowhead, longer the faster, fading in from the left to the pace blue. The time is in the duration's
/// color and the pace in the pace chart's blue, as in the splits table. Tapping a row highlights where the effort was on
/// the pace chart above (`highlighted`); tapping it again clears that.
struct ActivityBestEffortsView: View {
    let rows: [ActivityBestEffortRow]
    let measure: ActivityPaceMeasure
    @Binding var highlighted: BestEffortDistance?

    @ScaledMetric(relativeTo: .subheadline) private var titleWidth = 104.0
    @ScaledMetric(relativeTo: .subheadline) private var paceWidth = 68.0

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline) {
                Text("Best Efforts").accessibilityAddTraits(.isHeader)
                Spacer()
                if let selected = rows.first(where: { $0.id == highlighted }) {
                    Text(selected.spanText).monospacedDigit().accessibilityHidden(true)
                }
            }
            .font(.caption).foregroundStyle(.secondary)
            ForEach(rows) { row in
                Button {
                    highlighted = highlighted == row.id ? nil : row.id
                } label: {
                    line(row)
                }
                .buttonStyle(.plain)
                // The highlight reaches past the text, which stays in line with the header.
                .padding(.horizontal, -6)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Best \(row.id.spokenTitle)")
                .accessibilityValue(row.spokenValue(measure: measure))
                .accessibilityAddTraits(highlighted == row.id ? [.isButton, .isSelected] : .isButton)
                .accessibilityHint("Highlights it on the \(measure.style == .pace ? "pace" : "speed") chart")
                .accessibilityAction { highlighted = highlighted == row.id ? nil : row.id }
            }
        }
        .padding(.vertical, 4)
    }

    private func line(_ row: ActivityBestEffortRow) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                Text(row.id.title).foregroundStyle(.primary)
                Text(WorkoutBlockCard.durationText(row.seconds)).font(.caption).foregroundStyle(WorkoutColors.duration)
            }
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(width: titleWidth, alignment: .leading)
            GeometryReader { geometry in
                ArrowBar()
                    .fill(LinearGradient(colors: [Color.blue.opacity(0), Color.blue], startPoint: .leading, endPoint: .trailing))
                    .frame(width: geometry.size.width * row.fraction)
            }
            .frame(height: 18)
            Text(measure.text(row.value))
                .foregroundStyle(Color.blue)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: paceWidth, alignment: .trailing)
        }
        .font(.subheadline).monospacedDigit()
        .padding(.horizontal, 6)
        .padding(.vertical, 2)
        .background(
            RoundedRectangle(cornerRadius: 8).fill(Color.blue.opacity(highlighted == row.id ? 0.12 : 0)))
        .contentShape(Rectangle())
    }
}

/// A bar ending in an arrowhead point: straight until half its height from the end, then to a point in the middle.
struct ArrowBar: Shape {
    func path(in rect: CGRect) -> Path {
        let head = min(rect.height / 2, rect.width)
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - head, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX - head, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
