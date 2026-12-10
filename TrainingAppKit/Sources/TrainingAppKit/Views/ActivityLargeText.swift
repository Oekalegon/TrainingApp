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

/// A modifier of its own, so the height follows the capped text size and not the screen's.
private struct ActivityChartHeight: ViewModifier {
    private let least: CGFloat
    @ScaledMetric private var height: CGFloat

    init(height: CGFloat) {
        least = height
        _height = ScaledMetric(wrappedValue: height, relativeTo: .caption)
    }

    func body(content: Content) -> some View {
        content.frame(height: max(height, least))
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
