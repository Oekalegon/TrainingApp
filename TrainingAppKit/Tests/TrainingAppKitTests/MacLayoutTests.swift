#if os(macOS)
import Testing
@testable import TrainingAppKit

struct MacLayoutTests {
    @Test func theGraphsShrinkToLeaveTheWeeksTheirHeight() {
        // What 5 × 126 and the chrome leave over.
        #expect(MacLayout.graphs(window: 1117, weeks: 5) == .init(height: 317, isCompact: false))
    }

    @Test func aLaptopsWindowHasTheCompactCharts() {
        #expect(MacLayout.graphs(window: 897, weeks: 5) == .init(height: 152, isCompact: true))
        #expect(MacLayout.graphs(window: 748, weeks: 5) == .init(height: MacLayout.graphsMinHeight, isCompact: true))
    }

    @Test func aTallWindowsGraphsStopGrowing() {
        #expect(MacLayout.graphs(window: 1300, weeks: 4).height == 598)
        #expect(MacLayout.graphs(window: 2000, weeks: 6).height == MacLayout.graphsMaxHeight)
    }

    @Test func largerTextLeavesTheGraphsLess() {
        #expect(MacLayout.graphs(window: 1200, weeks: 5, textScale: 1.2).height
            < MacLayout.graphs(window: 1200, weeks: 5).height)
    }

    @Test func theMapAndChartsFollowTheInspector() {
        #expect(MacLayout.mapHeight(inspector: 850, hasProfile: true) == 357)
        #expect(MacLayout.mapHeight(inspector: 1400, hasProfile: true) == 510)
        #expect(MacLayout.mapHeight(inspector: 1400, hasProfile: false) == 400)
        #expect(MacLayout.mapHeight(inspector: 400, hasProfile: false) == 230)
        #expect(MacLayout.chartMaxHeight(inspector: 850) == 170)
        #expect(MacLayout.chartMaxHeight(inspector: 1400) == 240)
    }

    @Test func textSizeStepsStopAtTheEnds() {
        #expect(TextScale.step(from: 1, up: true) == 1.1)
        #expect(TextScale.step(from: 1, up: false) == 0.9)
        #expect(TextScale.step(from: 1.5, up: true) == 1.5)
        #expect(TextScale.step(from: 0.8, up: false) == 0.8)
    }
}
#endif
