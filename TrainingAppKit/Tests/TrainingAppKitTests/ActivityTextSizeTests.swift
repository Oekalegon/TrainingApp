import Testing
@testable import TrainingAppKit

struct ActivityTextSizeTests {
    @Test func allLabelsFitWhenApart() {
        #expect(ActivityTextSize.fittingLabels(starts: [0, 50, 100], widths: [30, 30, 30], limit: 200) == [true, true, true])
    }

    @Test func aLabelRunningIntoTheOneBeforeIsLeftOut() {
        // The second starts inside the first; the third is measured against the first, not the one left out.
        #expect(ActivityTextSize.fittingLabels(starts: [0, 20, 40], widths: [30, 30, 30], limit: 200) == [true, false, true])
    }

    @Test func aLabelPastTheEdgeIsLeftOut() {
        #expect(ActivityTextSize.fittingLabels(starts: [0, 180], widths: [30, 30], limit: 200) == [true, false])
    }

    @Test func aLabelWithoutAPositionTakesNoRoom() {
        #expect(ActivityTextSize.fittingLabels(starts: [.infinity, 0], widths: [30, 30], limit: 200) == [false, true])
    }
}
