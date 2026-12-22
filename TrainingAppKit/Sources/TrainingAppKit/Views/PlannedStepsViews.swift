import SwiftUI
import TrainingCore

/// A planned workout's intensity profile drawn in full (IOS-167): the bars of ``IntensityProfile`` in their zone's
/// colour, as tall as the zone is hard, along the width as time. With a step highlighted, the rest fades, as the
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

    /// The bars, one path per zone so that touching bars of a zone show no seam.
    private func draw(in context: inout GraphicsContext, size: CGSize, opacity: Double) {
        for zone in HeartRateZone.allCases {
            var bars = Path()
            let height = size.height * zone.barHeight
            for bar in profile.bars where bar.zone == zone {
                bars.addRect(CGRect(x: bar.start * size.width, y: size.height - height, width: bar.width * size.width, height: height))
            }
            context.fill(bars, with: .color(zone.color.opacity(opacity)))
        }
    }
}

/// The Steps card of the Planned Workout view (IOS-167): the intensity profile across the top and a compact table of
/// the steps under it, a repeated block's steps once under how many times they repeat. A tap pushes ``PlannedStepsDetailScreen`` (through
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
                ActivityTableSizing { PlannedStepsGrid(groups: table.groups) }.fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows every step, with where it lies in the workout")
    }
}

/// The compact table of the card: step (with its zone's colour), goal and target; a repeated block's steps indented
/// under a "Repeats × 5" header.
private struct PlannedStepsGrid: View {
    let groups: [PlannedStepTable.Group]

    /// How far a repeated block's steps are indented under their header.
    private static let repeatIndent: CGFloat = 14

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
            GridRow {
                Text("Step")
                Text("Goal").gridColumnAlignment(.trailing)
                Text("Target")
            }
            .appFont(.caption).foregroundStyle(.secondary)
            .accessibilityHidden(true)
            ForEach(groups) { group in
                if let header = group.headerText {
                    Divider()
                    GridRow {
                        // Not a Label: in a Grid cell its icon takes a column's worth of room before the text.
                        HStack(spacing: 6) {
                            Image(systemName: "repeat").imageScale(.small)
                            Text(header)
                        }
                        .appFont(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                            .gridCellColumns(3)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(group.spokenHeader ?? header)
                    .accessibilityAddTraits(.isHeader)
                }
                ForEach(group.rows) { row in
                    Divider().padding(.leading, group.isRepeated ? Self.repeatIndent : 0)
                    stepRow(row, indented: group.isRepeated)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func stepRow(_ row: PlannedStepTable.Row, indented: Bool) -> some View {
        GridRow {
            HStack(spacing: 6) {
                PlannedStepZoneMark(zone: row.zone)
                Text(row.title).minimumScaleFactor(0.7)
            }
            .padding(.leading, indented ? Self.repeatIndent : 0)
            Text(row.goal).fixedSize().foregroundStyle(row.end.tint)
            PlannedStepTarget(row: row).appFont(.subheadline)
        }
        .appFont(.subheadline).monospacedDigit().lineLimit(1)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(PlannedStepTable.spokenText(of: row))
    }
}

/// A step's zone as a short bar in its colour, as tall as the zone is hard, so it doesn't rest on colour alone. Room
/// is kept when there is no zone, so the names line up.
private struct PlannedStepZoneMark: View {
    let zone: HeartRateZone?

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.clear
            if let zone {
                RoundedRectangle(cornerRadius: 1.5).fill(zone.color).frame(height: 16 * zone.barHeight)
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
    /// The plan's course, for the Mac's map above the tabs to show the picked step on; `nil` without one.
    var courseLength: Double? = nil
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
                        Text("The profile shows each step as long as it is expected to take at your paces.").wrapsInListFooter()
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
        // A step's share of the expected time, taken as its share of the course: an estimate.
        .reportsPanelHighlight(courseLength.flatMap { length in
            highlightedSpan(in: table).map { ($0.lowerBound * length)...($0.upperBound * length) }
        })
        .detailScreenTitle("Steps")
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

/// One unfolded step: its zone, name and repeat, what ends it and its target.
private struct PlannedStepDetailRow: View {
    let row: PlannedStepTable.Row
    let isHighlighted: Bool

    var body: some View {
        HStack(spacing: 10) {
            PlannedStepZoneMark(zone: row.zone)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(row.title).appFont(.headline)
                    if let repeatText = row.repeatText {
                        Text(repeatText).appFont(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(row.goal).monospacedDigit().foregroundStyle(row.end.tint)
                }
                if row.target != nil {
                    PlannedStepTarget(row: row).appFont(.subheadline)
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
