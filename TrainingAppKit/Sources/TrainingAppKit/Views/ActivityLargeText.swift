import SwiftUI

/// How the activity screen's charts and tables behave at large Dynamic Type sizes (IOS-143). Their labels stand side by
/// side in a fixed width, so past ``largestSize`` they can only truncate or run into each other: the text stops growing there.
enum ActivityTextSize {
    static let largest = DynamicTypeSize.xxxLarge

    /// Which of the labels that start at `starts` (left to right) and are `widths` wide can be written without running
    /// into one already written or past `limit`.
    static func fittingLabels(starts: [Double], widths: [Double], limit: Double, gap: Double = 4) -> [Bool] {
        var taken = -Double.infinity
        return zip(starts, widths).map { start, width in
            guard start >= taken, start + width <= limit else { return false }
            taken = start + width + gap
            return true
        }
    }
}

extension View {
    /// A chart of the activity screen: its text stops at ``ActivityTextSize/largest``, and it grows with that text from
    /// `height`, so the axis labels don't take the plot's room. Apply it after the axes, which it must contain.
    func activityChartSizing(height: CGFloat) -> some View {
        modifier(ActivityChartHeight(height: height)).dynamicTypeSize(...ActivityTextSize.largest)
    }
}

extension EnvironmentValues {
    /// The most an activity's chart is high: set by the Mac's info panel, which has less room on a laptop.
    @Entry var activityChartMaxHeight: CGFloat = .infinity
}

/// A modifier of its own, so the height follows the capped text size and not the screen's.
private struct ActivityChartHeight: ViewModifier {
    private let least: CGFloat
    @ScaledMetric private var height: CGFloat
    @Environment(\.activityChartMaxHeight) private var most

    init(height: CGFloat) {
        least = height
        _height = ScaledMetric(wrappedValue: height, relativeTo: .caption)
    }

    func body(content: Content) -> some View {
        content.frame(height: min(max(height, least), most))
    }
}

/// A card's figures side by side, or one under the other where they don't fit, so none breaks in the middle (IOS-143).
struct ActivityFigures<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: 24) {
                content.fixedSize()
            }
            VStack(alignment: .leading, spacing: 8) {
                content
            }
        }
    }
}

/// A card's figures in equal columns across the card, four by default, so they line up from one row of figures to the
/// next; columns without a figure stay empty. Half as many at the accessibility text sizes. Each direct child takes a
/// column, and the values of a row share their bottom edge when one of the labels needs two lines.
struct ActivityFigureColumns<Content: View>: View {
    var columns = 4
    @ViewBuilder var content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Between the columns, and within a figure that takes two of them.
    static var spacing: CGFloat { 12 }

    var body: some View {
        let count = typeSize.isAccessibilitySize ? max(columns / 2, 1) : columns
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: Self.spacing, alignment: .bottomLeading), count: count),
            alignment: .leading, spacing: 8
        ) {
            content
        }
    }
}

/// A label over a value, as the activity screen's cards write a figure. The unit is written small after the value, as
/// the heart rate card does: one given as `unit`, or else the one at the end of `value` ("5:50 /km", "136 bpm", "48 m").
struct ActivityFigure: View {
    /// `text` with its unit small after the value, in the font of the surroundings: for the cells of a table.
    static func textWithSmallUnit(_ text: String, unitWeight: Font.Weight = .semibold) -> Text {
        let parts = split(text)
        return Text("\(Text(parts.value))\(Text(parts.unit.map { " \($0)" } ?? "").font(.caption.weight(unitWeight)))")
    }

    /// `text` as a value and its unit, for the formats the activity screen writes today: the unit is what follows the first
    /// space when that starts with a letter, a "/" or a "%" ("5:50 /100 m" is "5:50" and "/100 m", "120–133 bpm" is
    /// "120–133" and "bpm"), after a leading "< " or "> " that belongs to the value. A text without a unit, such as "+3:30" or
    /// "0:28:30", is all value. A text with words in it ("1 h 05 min") would be split wrongly: give such a figure its
    /// `unit` instead.
    static func split(_ text: String) -> (value: String, unit: String?) {
        // A leading "< " or "> " belongs to the value: "< 120 bpm".
        let sign = text.hasPrefix("< ") || text.hasPrefix("> ") ? 2 : 0
        let body = text.dropFirst(sign)
        guard let space = body.firstIndex(of: " ") else { return (text, nil) }
        let rest = body[body.index(after: space)...]
        guard let first = rest.first, first.isLetter || first == "/" || first == "%" else { return (text, nil) }
        return (String(text[..<space]), String(rest))
    }

    let label: String
    let value: String
    /// The unit, written small after the value. Pass it for a new figure; without it the unit is taken from the end of
    /// `value` by ``split(_:)``, which only knows today's formats.
    var unit: String? = nil
    var font: Font = .title3
    /// Where the label and the value sit: `.trailing` for a figure at the right edge of the card.
    var alignment: HorizontalAlignment = .leading
    /// The colour of the value; the surroundings' when nil.
    var valueColor: Color? = nil
    @Environment(\.textScale) private var textScale

    private func scaled(_ font: Font) -> Font {
        textScale == 1 ? font : font.scaled(by: textScale)
    }

    var body: some View {
        let parts = unit.map { (value: value, unit: Optional($0)) } ?? Self.split(value)
        VStack(alignment: alignment, spacing: 0) {
            Text(label).appFont(.caption).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            // `.font`, not `.appFont`: only a `Text` can go inside another. A view there is written out as its
            // description.
            Text("\(Text(parts.value).font(scaled(font.weight(.semibold))).monospacedDigit())\(Text(parts.unit.map { " \($0)" } ?? "").font(scaled(.caption.weight(.semibold))))")
                .foregroundStyle(valueColor.map { AnyShapeStyle($0) } ?? AnyShapeStyle(.foreground))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: alignment == .trailing ? .infinity : nil, alignment: alignment == .trailing ? .trailing : .leading)
        .accessibilityElement(children: .combine)
    }
}

/// A table at the largest text size, up to ``ActivityTextSize/largest``, at which its columns fit the width: a table of
/// five columns has room for less than the chart's labels do (IOS-143). The athlete's own size is the limit at smaller sizes.
struct ActivityTableSizing<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        ViewThatFits(in: .horizontal) {
            content.dynamicTypeSize(...ActivityTextSize.largest)
            content.dynamicTypeSize(...DynamicTypeSize.xxLarge)
            content.dynamicTypeSize(...DynamicTypeSize.xLarge)
            content.dynamicTypeSize(...DynamicTypeSize.large)
        }
    }
}
