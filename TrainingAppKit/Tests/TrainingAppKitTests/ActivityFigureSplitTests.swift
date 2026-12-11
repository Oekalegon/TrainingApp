import Testing
@testable import TrainingAppKit

@Suite("ActivityFigure.split")
struct ActivityFigureSplitTests {
    @Test("the unit after the first space is split off, as the cards write it small")
    func splitsUnits() {
        #expect(ActivityFigure.split("5:50 /km") == ("5:50", "/km"))
        #expect(ActivityFigure.split("1:45 /100 m") == ("1:45", "/100 m"))
        #expect(ActivityFigure.split("136 bpm") == ("136", "bpm"))
        #expect(ActivityFigure.split("4,9 km") == ("4,9", "km"))
        #expect(ActivityFigure.split("48 m") == ("48", "m"))
        #expect(ActivityFigure.split("100 %") == ("100", "%"))
        #expect(ActivityFigure.split("120–133 bpm") == ("120–133", "bpm"))
        #expect(ActivityFigure.split("< 120 bpm") == ("< 120", "bpm"))
    }

    @Test("a text without a unit is all value")
    func keepsPlainValues() {
        #expect(ActivityFigure.split("0:28:30") == ("0:28:30", nil))
        #expect(ActivityFigure.split("85") == ("85", nil))
        #expect(ActivityFigure.split("+3:30 +14 %") == ("+3:30 +14 %", nil))
        #expect(ActivityFigure.split("") == ("", nil))
    }
}
