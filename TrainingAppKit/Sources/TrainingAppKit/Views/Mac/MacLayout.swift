#if os(macOS)
import SwiftUI

/// How the Mac's window shares out its room, so that a laptop's screen keeps a usable calendar and a large one
/// loses nothing (the laptop layout, `docs/design/mac-app.md`).
enum MacLayout {
    /// The height a week of the calendar asks for, at normal text: its date and a workout's card. The graphs
    /// shrink to leave it that; the weeks share whatever they don't take.
    static let weekHeight: CGFloat = 106
    /// The band of cycles above a week.
    static let cycleBandHeight: CGFloat = 20
    /// The lowest the charts get, compact, and can still be read; on a shorter window the weeks give way.
    static let graphsMinHeight: CGFloat = 100
    static let graphsMaxHeight: CGFloat = 600
    /// Below this the three charts are too low to read, and the compact pair is shown.
    static let fullGraphsMinHeight: CGFloat = 220
    /// What is above the weeks besides the charts: the figures, the charts' names and the weekdays.
    static let calendarChromeHeight: CGFloat = 170
    /// The same for the compact charts, which have no names.
    static let compactChromeHeight: CGFloat = 115

    struct Graphs: Equatable {
        /// The height of the charts together.
        let height: CGFloat
        /// Form and load only, without the charts' names.
        let isCompact: Bool
    }

    /// The charts get what the weeks leave over, but no more than a bit under half the window. Where that is
    /// too little for all three, monotony's chart makes way; its figure stays above the others.
    static func graphs(window: CGFloat, weeks: Int, textScale: CGFloat = 1) -> Graphs {
        let weeksHeight = CGFloat(weeks) * (weekHeight + cycleBandHeight)
        let full = min(window - (weeksHeight + calendarChromeHeight) * textScale, window * 0.46, graphsMaxHeight)
        if full >= fullGraphsMinHeight { return Graphs(height: full, isCompact: false) }
        let compact = window - (weeksHeight + compactChromeHeight) * textScale
        return Graphs(height: max(graphsMinHeight, min(compact, fullGraphsMinHeight)), isCompact: true)
    }

    /// The height of the inspector's route map, with or without the elevation profile over its bottom.
    static func mapHeight(inspector: CGFloat, hasProfile: Bool) -> CGFloat {
        let most: CGFloat = hasProfile ? 510 : 400
        return max(230, min(inspector * (hasProfile ? 0.42 : 0.34), most))
    }

    /// The most a chart in the inspector's tabs is high.
    static func chartMaxHeight(inspector: CGFloat) -> CGFloat {
        max(140, min(inspector * 0.2, 240))
    }
}
#endif
