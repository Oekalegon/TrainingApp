#if os(macOS)
import SwiftUI
import TrainingCore

/// The micro-cycles of the plan in use over the days of one week (MAC-106), in their phases' colours, and a
/// recovery micro-cycle on the secondary colour instead. A click selects the micro-cycle.
struct CycleBand: View {
    let viewModel: MonthCalendarViewModel
    let segments: [MonthCalendarViewModel.CycleSegment]

    /// Low, since the weeks are short under the graphs in a small window.
    static let height: CGFloat = 19

    var body: some View {
        GeometryReader { week in
            let day = week.size.width / 7
            ForEach(segments) { segment in
                bar(segment)
                    .frame(width: max(day * CGFloat(segment.days) - 2, 0), height: Self.height - 1)
                    .offset(x: day * CGFloat(segment.column) + 1, y: 1)
            }
        }
        .frame(height: Self.height)
    }

    private func bar(_ segment: MonthCalendarViewModel.CycleSegment) -> some View {
        let isSelected = viewModel.selectedCycleID == segment.cycleID
        return Text(segment.label ?? "")
            .appFont(.callout.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background(
                (segment.isRecovery ? Color.secondary : segment.phase.color).opacity(0.28),
                in: RoundedRectangle(cornerRadius: 3)
            )
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: 3).strokeBorder(Color.accentColor, lineWidth: 2)
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { select(segment) }
            .help(segment.description)
            .accessibilityElement()
            .accessibilityLabel("Micro-cycle: \(segment.description)")
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { select(segment) }
    }

    private func select(_ segment: MonthCalendarViewModel.CycleSegment) {
        Task { await viewModel.select(cycleID: segment.cycleID) }
    }
}

extension CyclePhase {
    /// The phase's colour in the calendar and the Plans side. The phase is always named beside it.
    var color: Color {
        switch self {
        case .conditioning: .teal
        case .base: .blue
        case .structural: .indigo
        case .specific, .build: .orange
        case .peak: .red
        case .taper: .purple
        case .race: .pink
        case .recovery: .green
        default: .gray
        }
    }
}
#endif
