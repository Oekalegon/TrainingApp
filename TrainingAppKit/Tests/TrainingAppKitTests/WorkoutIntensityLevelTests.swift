import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Card style and workout colors (IOS-101)")
struct WorkoutIntensityLevelTests {
    @Test("the five heart-rate zones fall into low, moderate and high")
    func zones() {
        #expect(HeartRateZone.allCases.map(WorkoutIntensityLevel.init) == [.low, .low, .moderate, .high, .high])
    }

    @Test("an intensity category has the level of the zones it covers")
    func categories() {
        #expect(WorkoutIntensityLevel(IntensityCategory.veryLow) == .low)
        #expect(WorkoutIntensityLevel(IntensityCategory.low) == .low)
        #expect(WorkoutIntensityLevel(IntensityCategory.medium) == .moderate)
        #expect(WorkoutIntensityLevel(IntensityCategory.high) == .high)
    }

    @Test("each level has its own colour, and a harder one a taller bar that fits the profile")
    func bars() {
        #expect(WorkoutIntensityLevel.allCases.map(\.color) == [.green, .yellow, .red])
        let heights = WorkoutIntensityLevel.allCases.map(\.barHeight)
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
