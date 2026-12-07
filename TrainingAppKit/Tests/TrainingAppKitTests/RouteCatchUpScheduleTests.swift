import Testing
import TrainingCore

@testable import TrainingAppKit

@Suite("RouteCatchUpSchedule (MAC-108)")
struct RouteCatchUpScheduleTests {
    @Test("Another pass follows only a pass that did something and left work")
    func continues() {
        #expect(RouteCatchUpSchedule.continues(after: RouteCatchUpResult(routesSaved: 3, remaining: 10)))
        #expect(RouteCatchUpSchedule.continues(after: RouteCatchUpResult(checkedWithoutRoute: 1, remaining: 1)))
        #expect(!RouteCatchUpSchedule.continues(after: RouteCatchUpResult(routesSaved: 50, remaining: 0)))
        #expect(!RouteCatchUpSchedule.continues(after: RouteCatchUpResult(failed: 50, remaining: 20)))
        #expect(!RouteCatchUpSchedule.continues(after: nil))
    }
}
