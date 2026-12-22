import SwiftUI

/// A card's figures in columns (IOS-101): duration, distance, climb and then the load (TRIMP), all in the same
/// bold font, a step below the workout's name. A linked plan's expected values make a second row in a tertiary
/// colour, each directly under the value it compares with. Used by ``WorkoutCard`` and the Mac calendar's cards,
/// which leave columns out when a day is narrow.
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
    var indent: CGFloat = WorkoutCardStyle.secondLineIndent
    var size: CardStyle.Size = .regular

    @ScaledMetric(relativeTo: .body) private var titleCapHeight = WorkoutCardStyle.titleCapHeight
    @ScaledMetric(relativeTo: .body) private var titleDescent = WorkoutCardStyle.titleDescent

    /// The columns either row has a value in; the others take no room.
    nonisolated static func columns(_ figures: Row, planned: Row?) -> [Column] {
        Column.allCases.filter { figures[$0] != nil || planned?[$0] != nil }
    }

    var body: some View {
        switch size {
        case .regular:
            // A row with every figure can be wider than the space under the name, so it first gives up the indent
            // and starts under the badge. On a narrow phone the figures then step down once, all together, so the
            // columns stay aligned. At large text sizes they wrap onto further rows rather than shrink away what
            // was asked for.
            ViewThatFits(in: .horizontal) {
                underName(grid(.subheadline))
                underBadge(grid(.subheadline))
                underName(grid(.footnote))
                underBadge(grid(.footnote))
                underBadge(grid(.subheadline, columnsPerRow: 2))
                underBadge(grid(.subheadline, columnsPerRow: 1))
            }
        case .compact:
            // A day of the calendar can be very narrow. The figures then give up the indent, and after that columns
            // are left out, one at a time, rather than wrapped or shrunk.
            let columns = Self.columns(figures, planned: planned)
            ViewThatFits(in: .horizontal) {
                grid(.callout, showing: columns).padding(.leading, indent)
                ForEach(0...Self.droppingOrder.count, id: \.self) { count in
                    grid(.callout, showing: Self.columns(columns, dropping: count))
                }
            }
        }
    }

    /// The columns a narrow card of the calendar gives up, the first one first.
    nonisolated static let droppingOrder: [Column] = [.climb, .distance, .load]

    /// `columns` without the first `count` of ``droppingOrder``, though never without all of them.
    nonisolated static func columns(_ columns: [Column], dropping count: Int) -> [Column] {
        var shown = columns
        for column in droppingOrder.prefix(count) where shown.count > 1 {
            shown.removeAll { $0 == column }
        }
        return shown
    }

    /// The figures right under the name, beside the lower part of the badge.
    private func underName(_ figures: some View) -> some View {
        figures.padding(.leading, indent)
    }

    /// The figures from the leading edge, kept clear of the badge, which reaches below a name of one line.
    private func underBadge(_ figures: some View) -> some View {
        figures.padding(.top, WorkoutCardStyle.badgeOverhang(capHeight: titleCapHeight, descent: titleDescent))
    }

    /// The columns in groups of at most `columnsPerRow` (all of them by default), each group a row of values with
    /// the planned ones under it.
    nonisolated static func groups(_ columns: [Column], columnsPerRow: Int?) -> [[Column]] {
        guard let columnsPerRow, columnsPerRow > 0 else { return columns.isEmpty ? [] : [columns] }
        return stride(from: 0, to: columns.count, by: columnsPerRow).map {
            Array(columns[$0..<min($0 + columnsPerRow, columns.count)])
        }
    }

    private func grid(_ style: Font.TextStyle, columnsPerRow: Int? = nil, showing: [Column]? = nil) -> some View {
        let groups = Self.groups(showing ?? Self.columns(figures, planned: planned), columnsPerRow: columnsPerRow)
        let spacing = size == .regular ? WorkoutCardStyle.figureSpacing : 8
        return Grid(alignment: .leading, horizontalSpacing: spacing, verticalSpacing: 2) {
            ForEach(groups, id: \.self) { group in
                GridRow {
                    ForEach(group, id: \.self) { column in
                        cell(column, value: figures[column], isPlanned: false)
                    }
                }
                if let planned, group.contains(where: { planned[$0] != nil }) {
                    GridRow {
                        ForEach(group, id: \.self) { column in
                            cell(column, value: planned[column], isPlanned: true)
                        }
                    }
                }
            }
        }
        .appFont(.system(style).bold().monospacedDigit())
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
