#if os(macOS)
import SwiftUI

/// How the Mac's window shares out its room, so that a laptop's screen keeps a usable calendar and a large one
/// loses nothing (the laptop layout, `docs/design/mac-app.md`).
enum MacLayout {
    /// The height a week of the calendar asks for, at normal text: its date and a workout's card. The graphs
    /// shrink to leave it that; the weeks share whatever they don't take.
    static let weekHeight: CGFloat = 106
    /// The lowest a week gets when the graphs are dragged tall: its date and a card of two lines.
    static let weekMinHeight: CGFloat = 86
    /// The band of cycles above a week.
    static let cycleBandHeight: CGFloat = 20
    /// The lowest the charts get, compact, and can still be read; on a shorter window the weeks give way.
    static let graphsMinHeight: CGFloat = 100
    static let graphsMaxHeight: CGFloat = 600
    /// The most of the window the graphs take, with their figures and names.
    static let graphsShare: CGFloat = 0.25
    /// What of that is not the charts themselves: the figures, the charts' names and the space around them.
    static let panelChromeHeight: CGFloat = 125
    static let compactPanelChromeHeight: CGFloat = 50
    /// Below this the three charts are too low to read, and the compact pair is shown.
    static let fullGraphsMinHeight: CGFloat = 150
    /// What is above the weeks besides the charts: the panel's own, and the weekdays.
    static let calendarChromeHeight: CGFloat = 170
    /// The same for the compact charts, which have no names.
    static let compactChromeHeight: CGFloat = 115

    struct Graphs: Equatable {
        /// The height of the charts together.
        let height: CGFloat
        /// Form and load only, without the charts' names.
        let isCompact: Bool
    }

    /// The graphs take a quarter of the window, and less when the weeks need more. Where that is too little for
    /// all three charts, monotony's makes way; its figure stays above the others.
    ///
    /// A height `chosen` by dragging is kept instead, as far as the window lets the weeks stay readable.
    static func graphs(window: CGFloat, weeks: Int, textScale: CGFloat = 1, chosen: CGFloat? = nil) -> Graphs {
        if let chosen {
            let most = window - (CGFloat(weeks) * (weekMinHeight + cycleBandHeight) + compactChromeHeight) * textScale
            let height = max(graphsMinHeight, min(chosen, most))
            return Graphs(height: height, isCompact: height < fullGraphsMinHeight)
        }
        let weeksHeight = CGFloat(weeks) * (weekHeight + cycleBandHeight)
        let panel = window * graphsShare
        let full = min(
            panel - panelChromeHeight * textScale,
            window - (weeksHeight + calendarChromeHeight) * textScale, graphsMaxHeight)
        if full >= fullGraphsMinHeight { return Graphs(height: full, isCompact: false) }
        let compact = min(
            panel - compactPanelChromeHeight * textScale,
            window - (weeksHeight + compactChromeHeight) * textScale, graphsMaxHeight)
        return Graphs(height: max(graphsMinHeight, compact), isCompact: true)
    }

    /// How far the inspector's map runs on under the tab bar, behind the tabs' first cards.
    static let mapTailHeight: CGFloat = 320
    /// What the tabs' content keeps of the panel, at least.
    static let tabContentMinHeight: CGFloat = 200

    /// The side of the square of bare map at the top of the inspector: its width, or less where a short window would
    /// leave the tabs too little. `below` is what is between the square and the tabs' content.
    static func mapSide(width: CGFloat, height: CGFloat, below: CGFloat) -> CGFloat {
        max(200, min(width, height - below - tabContentMinHeight))
    }

    /// The smallest the map gets when it is scrolled away.
    static let mapMinSide: CGFloat = 150

    /// How much of the map is scrolled away after a scroll of `delta` points, negative when the content moves up. It grows
    /// again only when the content under the pointer is at its top. `spare` is how much of the content doesn't fit under
    /// the whole map: it shrinks no further than that, and not at all when everything fits.
    static func mapCollapse(_ collapse: CGFloat, delta: CGFloat, mapSide: CGFloat, atTop: Bool, spare: CGFloat) -> CGFloat {
        let most = max(0, min(mapSide - mapMinSide, spare))
        let now = min(collapse, most)
        if delta > 0, !atTop { return now }
        return min(max(now - delta, 0), most)
    }

    /// The most a chart in the inspector's tabs is high.
    static func chartMaxHeight(inspector: CGFloat) -> CGFloat {
        max(140, min(inspector * 0.2, 240))
    }
}
#endif
