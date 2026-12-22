#if os(macOS)
import Testing
@testable import TrainingAppKit

struct MacLayoutTests {
    @Test func theGraphsTakeAQuarterOfTheWindow() {
        // A quarter, less the figures and names.
        #expect(MacLayout.graphs(window: 1100, weeks: 5) == .init(height: 150, isCompact: false))
        #expect(MacLayout.graphs(window: 1300, weeks: 4) == .init(height: 200, isCompact: false))
    }

    @Test func aLaptopsWindowHasTheCompactCharts() {
        #expect(MacLayout.graphs(window: 897, weeks: 5) == .init(height: 152, isCompact: true))
        #expect(MacLayout.graphs(window: 897, weeks: 4) == .init(height: 174.25, isCompact: true))
        #expect(MacLayout.graphs(window: 748, weeks: 5) == .init(height: MacLayout.graphsMinHeight, isCompact: true))
    }

    @Test func aVeryTallWindowsGraphsStopGrowing() {
        #expect(MacLayout.graphs(window: 3200, weeks: 6).height == MacLayout.graphsMaxHeight)
    }

    @Test func largerTextLeavesTheGraphsLess() {
        #expect(MacLayout.graphs(window: 1200, weeks: 5, textScale: 1.2).height
            < MacLayout.graphs(window: 1200, weeks: 5).height)
    }

    @Test func theMapIsSquareUnlessTheTabsWouldHaveNoRoom() {
        #expect(MacLayout.mapSide(width: 420, height: 897, below: 180) == 420)
        #expect(MacLayout.mapSide(width: 640, height: 897, below: 180) == 517)
        #expect(MacLayout.mapSide(width: 420, height: 400, below: 180) == 200)
    }

    @Test func scrollingShrinksTheMapAndGrowsItOnlyFromTheTop() {
        #expect(MacLayout.mapCollapse(0, delta: -40, mapSide: 420, atTop: true) == 40)
        #expect(MacLayout.mapCollapse(260, delta: -40, mapSide: 420, atTop: true) == 270)
        #expect(MacLayout.mapCollapse(100, delta: 30, mapSide: 420, atTop: false) == 100)
        #expect(MacLayout.mapCollapse(20, delta: 30, mapSide: 420, atTop: true) == 0)
        #expect(MacLayout.mapCollapse(0, delta: -40, mapSide: 140, atTop: true) == 0)
    }

    @Test func theChartsFollowTheInspector() {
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
