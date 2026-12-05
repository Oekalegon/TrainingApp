import SwiftUI

/// A card's figures in columns (IOS-101): duration, distance, climb and then the load (TRIMP), all in the same
/// bold font, a step below the workout's name. A linked plan's expected values make a second row in a tertiary colour, each directly under the
/// value it compares with. Used by `ActivityCard` and `PlannedActivityCard`.
struct WorkoutFigures: View {
    /// One row's formatted values; `nil` where there is nothing to show.
    struct Row: Equatable {
        var duration: String?
        var distance: String?
        var climb: String?
        var load: String?

        var isEmpty: Bool { duration == nil && distance == nil && climb == nil && load == nil }

        subscript(column: Column) -> String? {
            switch column {
            case .duration: duration
            case .distance: distance
            case .climb: climb
            case .load: load
            }
        }
    }

    /// The columns, in the order they are shown: the load is the rightmost.
    enum Column: CaseIterable {
        case duration, distance, climb, load

        /// The symbol before the value, for the load, which has no unit to name it. The climb goes without one:
        /// its colour and its place next to the distance set it apart.
        var symbolName: String? {
            switch self {
            case .duration, .distance, .climb: nil
            case .load: TrainingMetricKind.load.icon
            }
        }

        /// The value's colour; the load's is the text colour.
        var color: Color {
            switch self {
            case .duration: WorkoutColors.duration
            case .distance: WorkoutColors.distance
            case .climb: WorkoutColors.climb
            case .load: .primary
            }
        }
    }

    let figures: Row
    var planned: Row? = nil
    /// `false` on a missed workout, whose figures stay in the surrounding secondary colour, as nothing was done.
    var isColored = true
    /// How far the figures start from the leading edge, to stand under the name. Given up before any size is.
    var indent: CGFloat = TimelineCardStyle.secondLineIndent

    /// The columns either row has a value in; the others take no room.
    nonisolated static func columns(_ figures: Row, planned: Row?) -> [Column] {
        Column.allCases.filter { figures[$0] != nil || planned?[$0] != nil }
    }

    var body: some View {
        // A row with every figure is wider than the space under the name, so it first gives up the indent and
        // starts under the badge. Only on a narrow phone, or at large text sizes, do the figures step down, all
        // together, so the columns stay aligned and no single value shrinks on its own.
        ViewThatFits(in: .horizontal) {
            underName(grid(.headline))
            grid(.headline)
            underName(grid(.subheadline))
            grid(.subheadline)
            grid(.footnote)
            grid(.caption)
        }
    }

    /// The figures under the name, moved up toward it. Ones that start under the badge stay clear of it.
    private func underName(_ figures: some View) -> some View {
        figures
            .padding(.leading, indent)
            .padding(.top, -TimelineCardStyle.secondLineLift)
    }

    private func grid(_ style: Font.TextStyle) -> some View {
        let columns = Self.columns(figures, planned: planned)
        return Grid(alignment: .leading, horizontalSpacing: TimelineCardStyle.figureSpacing, verticalSpacing: 2) {
            GridRow {
                ForEach(columns, id: \.self) { column in
                    cell(column, value: figures[column], isPlanned: false)
                }
            }
            if let planned, !planned.isEmpty {
                GridRow {
                    ForEach(columns, id: \.self) { column in
                        cell(column, value: planned[column], isPlanned: true)
                    }
                }
            }
        }
        .font(.system(style).bold().monospacedDigit())
        .lineLimit(1)
    }

    @ViewBuilder
    private func cell(_ column: Column, value: String?, isPlanned: Bool) -> some View {
        if let value {
            HStack(spacing: 3) {
                if let symbolName = column.symbolName {
                    // The planned load goes without its bolt, but keeps its room so the numbers line up.
                    Image(systemName: symbolName)
                        .imageScale(.small)
                        .opacity(isPlanned ? 0 : 1)
                }
                Text(value)
            }
            .foregroundStyle(style(of: column, isPlanned: isPlanned))
            .fixedSize()
        } else {
            Color.clear.gridCellUnsizedAxes([.horizontal, .vertical])
        }
    }

    private func style(of column: Column, isPlanned: Bool) -> AnyShapeStyle {
        if isPlanned { AnyShapeStyle(.tertiary) }
        else if isColored { AnyShapeStyle(column.color) }
        else { AnyShapeStyle(.secondary) }
    }
}
