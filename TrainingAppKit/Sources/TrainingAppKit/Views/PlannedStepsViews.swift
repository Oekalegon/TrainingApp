import SwiftUI
import TrainingCore

/// A planned workout's intensity profile drawn in full (IOS-167): the bars of ``IntensityProfile`` in their level's
/// colour, as tall as the level is hard, along the width as time. With a step highlighted, the rest fades, as the
/// activity's charts fade around a tapped step (IOS-126).
///
/// Decorative for VoiceOver apart from its summary: the rows below say each step.
struct PlannedProfileStrip: View {
    let profile: IntensityProfile
    /// The highlighted step's stretch of the width; `nil` for none.
    var highlight: ClosedRange<Double>? = nil

    /// How opaque the bars outside a highlighted step are.
    static let fadedOpacity = 0.25

    var body: some View {
        Canvas { context, size in
            draw(in: &context, size: size, opacity: highlight == nil ? 1 : Self.fadedOpacity)
            if let highlight {
                var lit = context
                lit.clip(to: Path(CGRect(
                    x: highlight.lowerBound * size.width, y: 0,
                    width: (highlight.upperBound - highlight.lowerBound) * size.width, height: size.height)))
                draw(in: &lit, size: size, opacity: 1)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(profile.spokenSpread())
    }

    /// The bars, one path per level so that touching bars of a level show no seam.
    private func draw(in context: inout GraphicsContext, size: CGSize, opacity: Double) {
        for level in WorkoutIntensityLevel.allCases {
            var bars = Path()
            let height = size.height * level.barHeight
            for bar in profile.bars where bar.level == level {
                bars.addRect(CGRect(x: bar.start * size.width, y: size.height - height, width: bar.width * size.width, height: height))
            }
            context.fill(bars, with: .color(level.color.opacity(opacity)))
        }
    }
}

/// The Steps card of the Planned Workout view (IOS-167): the intensity profile across the top and a compact table of
/// the steps under it, a repeated step once with its count. A tap pushes ``PlannedStepsDetailScreen`` (through
/// `onSelect`).
struct PlannedStepsCard: View {
    let table: PlannedStepTable
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            VStack(alignment: .leading, spacing: 12) {
                if let profile = table.profile {
                    PlannedProfileStrip(profile: profile).frame(height: 36)
                }
                // At the largest text sizes, the largest at which the columns fit, as the activity's tables (IOS-143).
                ActivityTableSizing { PlannedStepsGrid(rows: table.compactRows) }.fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows every step, with where it lies in the workout")
    }
}

/// The compact table of the card: step (with its level's colour and repeat count), goal and target.
private struct PlannedStepsGrid: View {
    let rows: [PlannedStepTable.Row]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
            GridRow {
                Text("Step")
                Text("Goal").gridColumnAlignment(.trailing)
                Text("Target")
            }
            .font(.caption).foregroundStyle(.secondary)
            .accessibilityHidden(true)
            ForEach(rows) { row in
                Divider()
                GridRow {
                    HStack(spacing: 6) {
                        PlannedStepLevelMark(level: row.level)
                        Text(row.title).minimumScaleFactor(0.7)
                        if let repeatText = row.repeatText {
                            Text(repeatText).font(.caption).foregroundStyle(.secondary).fixedSize()
                        }
                    }
                    Text(row.goal).fixedSize().foregroundStyle(row.end.tint)
                    PlannedStepTarget(row: row).font(.subheadline)
                }
                .font(.subheadline).monospacedDigit().lineLimit(1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(PlannedStepTable.spokenText(of: row))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A step's level as a short bar in its colour, as tall as the level is hard, so it doesn't rest on colour alone. Room
/// is kept when there is no level, so the names line up.
private struct PlannedStepLevelMark: View {
    let level: WorkoutIntensityLevel?

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
            if let level {
                RoundedRectangle(cornerRadius: 1.5).fill(level.color).frame(height: 16 * level.barHeight)
            }
        }
        .frame(width: 4, height: 16)
        .accessibilityHidden(true)
    }
}

/// A step's target with its symbol, or a dash without one.
private struct PlannedStepTarget: View {
    let row: PlannedStepTable.Row

    var body: some View {
        if let target = row.target {
            // Not a Label: in a Grid cell its icon takes a column's worth of room before the text.
            HStack(spacing: 4) {
                Image(systemName: row.targetSymbol ?? "target").imageScale(.small)
                Text(target)
            }
            .foregroundStyle(.secondary)
        } else {
            Text("–").foregroundStyle(.secondary)
        }
    }
}

/// The Steps detail screen (IOS-167): every step in the order it is run, repetitions unfolded, under the intensity
/// profile, which stays in view while the rows scroll. Tapping a step highlights it on the profile, as the activity's
/// planned workout detail does (IOS-126).
struct PlannedStepsDetailScreen: View {
    let viewModel: PlannedWorkoutDetailViewModel
    @State private var highlighted: Int?

    var body: some View {
        // Read live: an edit made while this screen is open changes the steps.
        let table = viewModel.stepTable()
        List {
            if let table {
                Section {
                    ForEach(table.rows) { row in
                        PlannedStepDetailRow(row: row, isHighlighted: row.id == highlighted)
                            .contentShape(Rectangle())
                            .onTapGesture { toggle(row) }
                            .modifier(HighlightsOnProfile(isEnabled: table.profile != nil && row.span != nil))
                    }
                } footer: {
                    if table.profile != nil {
                        Text("The profile shows each step as long as it is expected to take at your paces.")
                    }
                }
            } else {
                ContentUnavailableView("No Steps", systemImage: "list.bullet")
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let profile = table?.profile {
                PlannedProfileStrip(profile: profile, highlight: highlightedSpan(in: table))
                    .frame(height: 56)
                    .padding(.horizontal)
                    .padding(.vertical, 8)
                    .background(.regularMaterial)
            }
        }
        // An edit that changes the steps leaves no other step lit under the old one's number.
        .onChange(of: table?.rows) { highlighted = nil }
        .navigationTitle("Steps")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func toggle(_ row: PlannedStepTable.Row) {
        guard row.span != nil else { return }
        highlighted = highlighted == row.id ? nil : row.id
    }

    private func highlightedSpan(in table: PlannedStepTable?) -> ClosedRange<Double>? {
        guard let highlighted, let table, highlighted < table.rows.count else { return nil }
        return table.rows[highlighted].span
    }
}

/// One unfolded step: its level, name and repeat, what ends it and its target.
private struct PlannedStepDetailRow: View {
    let row: PlannedStepTable.Row
    let isHighlighted: Bool

    var body: some View {
        HStack(spacing: 10) {
            PlannedStepLevelMark(level: row.level)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(row.title).font(.headline)
                    if let repeatText = row.repeatText {
                        Text(repeatText).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(row.goal).monospacedDigit().foregroundStyle(row.end.tint)
                }
                if row.target != nil {
                    PlannedStepTarget(row: row).font(.subheadline)
                }
            }
        }
        .padding(.vertical, 2)
        .listRowBackground(isHighlighted ? Color.accentColor.opacity(0.18) : nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PlannedStepTable.spokenText(of: row))
        .accessibilityAddTraits(isHighlighted ? .isSelected : [])
    }
}

/// Makes a row that highlights its step on the profile a button for VoiceOver.
private struct HighlightsOnProfile: ViewModifier {
    let isEnabled: Bool

    func body(content: Content) -> some View {
        if isEnabled {
            content
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Highlights this step on the intensity profile")
        } else {
            content
        }
    }
}
