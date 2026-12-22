#if os(macOS)
import SwiftUI

/// How the Mac's window shares out its room, so that a laptop's screen keeps a usable calendar and a large one
/// loses nothing (the laptop layout, `docs/design/mac-app.md`).
enum MacLayout {
    /// The lowest a week of the calendar gets, at normal text: its date and a workout's card. The grid scrolls
    /// when its weeks don't fit.
    static let weekMinHeight: CGFloat = 84
    /// The band of cycles above a week.
    static let cycleBandHeight: CGFloat = 20
    /// The lowest the three graphs get together and still have room for the zones' names.
    static let graphsMinHeight: CGFloat = 220
    static let graphsMaxHeight: CGFloat = 600
    /// What is above the weeks besides the three charts: the figures, the charts' names and the weekdays.
    static let calendarChromeHeight: CGFloat = 150

    /// The height of the three graphs: what the weeks leave over at their lowest, but no more than a bit under
    /// half the window.
    static func graphsHeight(window: CGFloat, weeks: Int, textScale: CGFloat = 1) -> CGFloat {
        let left = window - (CGFloat(weeks) * (weekMinHeight + cycleBandHeight) + calendarChromeHeight) * textScale
        let most = min(window * 0.46, graphsMaxHeight)
        return max(graphsMinHeight, min(left, most))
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
