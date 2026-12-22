#if os(macOS)
import Testing
@testable import TrainingAppKit

struct MacLayoutTests {
    @Test func aLaptopsWindowLeavesTheWeeksTheirHeight() {
        // 840 points: five weeks at their lowest and the chrome leave less than the graphs' least.
        #expect(MacLayout.graphsHeight(window: 840, weeks: 5) == MacLayout.graphsMinHeight)
        #expect(MacLayout.graphsHeight(window: 1000, weeks: 5) == 330)
    }

    @Test func aLargeScreenKeepsItsGraphs() {
        #expect(MacLayout.graphsHeight(window: 1300, weeks: 5) == 598)
        #expect(MacLayout.graphsHeight(window: 2000, weeks: 6) == MacLayout.graphsMaxHeight)
    }

    @Test func largerTextLeavesTheGraphsLess() {
        #expect(MacLayout.graphsHeight(window: 1200, weeks: 5, textScale: 1.2)
            < MacLayout.graphsHeight(window: 1200, weeks: 5))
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
