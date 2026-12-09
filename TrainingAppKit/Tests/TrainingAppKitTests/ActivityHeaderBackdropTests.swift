import Testing
@testable import TrainingAppKit

struct ActivityHeaderBackdropTests {
    @Test func progressRunsFromClearToBackground() {
        #expect(ActivityHeaderBackdrop.progress(offset: 0, over: 300) == 0)
        #expect(ActivityHeaderBackdrop.progress(offset: 150, over: 300) == 0.5)
        #expect(ActivityHeaderBackdrop.progress(offset: 300, over: 300) == 1)
    }

    @Test func progressStaysWithinBounds() {
        #expect(ActivityHeaderBackdrop.progress(offset: -80, over: 300) == 0)
        #expect(ActivityHeaderBackdrop.progress(offset: 900, over: 300) == 1)
        #expect(ActivityHeaderBackdrop.progress(offset: 50, over: 0) == 0)
    }

    @Test func progressStartsGently() {
        #expect(ActivityHeaderBackdrop.progress(offset: 30, over: 300) < 0.1)
    }
}
