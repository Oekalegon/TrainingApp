import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Card style and workout colors (IOS-101)")
struct WorkoutCardStyleTests {
    @Test("each zone's profile bar has the zone's own colour, and a harder one a taller bar that fits the profile")
    func bars() {
        #expect(HeartRateZone.allCases.map(\.color) == [.blue, .green, .yellow, .orange, .red])
        let heights = HeartRateZone.allCases.map(\.barHeight)
        #expect(heights == heights.sorted())
        #expect(Set(heights).count == heights.count)
        #expect(heights.allSatisfy { $0 > 0 && $0 <= 1 })
    }

    @Test("only a card for something that is there has no outline; a planned one's is solid and heavier than a missed one's")
    func outlines() {
        #expect(CardStyle.outline(for: .filled) == nil)
        let planned = CardStyle.outline(for: .planned)?.style
        let missed = CardStyle.outline(for: .missed)?.style
        #expect(planned?.dash.isEmpty == true)
        #expect(missed?.dash.isEmpty == true)
        #expect((planned?.lineWidth ?? 0) > (missed?.lineWidth ?? 0))
    }
}
