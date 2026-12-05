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

    @Test("only a card for something that is there has no outline, and a planned one's is dashed")
    func outlines() {
        #expect(CardStyle.outline(for: .filled) == nil)
        #expect(CardStyle.outline(for: .planned)?.style.dash.isEmpty == false)
        #expect(CardStyle.outline(for: .missed)?.style.dash.isEmpty == true)
    }

    @Test("a card's second line shows what there is of duration and distance")
    func extent() {
        #expect(TimelineCardStyle.extentText(duration: nil, distance: nil, isColored: true) == nil)
        #expect(TimelineCardStyle.extentText(duration: "0:45:00", distance: nil, isColored: true) != nil)
        #expect(TimelineCardStyle.extentText(duration: nil, distance: "8 km", isColored: false) != nil)
    }
}
