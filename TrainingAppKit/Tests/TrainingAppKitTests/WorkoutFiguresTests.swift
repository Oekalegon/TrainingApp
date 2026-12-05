import Foundation
import Testing
@testable import TrainingAppKit

@Suite("WorkoutFigures")
struct WorkoutFiguresTests {
    @Test("climb stands next to the distance and the load is rightmost")
    func order() {
        let row = WorkoutFigures.Row(duration: "1:40:00", distance: "18 km", climb: "1.2 km", load: "142")
        #expect(WorkoutFigures.columns(row, planned: nil) == [.duration, .distance, .climb, .load])
    }

    @Test("a climb is in whole meters, also when it is more than a kilometer")
    func ascent() {
        let locale = Locale(identifier: "en_US")
        #expect(TimelineCardStyle.ascentText(meters: 1240.4, locale: locale) == "1,240 m")
        #expect(TimelineCardStyle.ascentText(meters: 86, locale: locale) == "86 m")
    }

    @Test("a column without a value in either row takes no room")
    func emptyColumns() {
        let row = WorkoutFigures.Row(duration: "0:10:45", load: "42")
        #expect(WorkoutFigures.columns(row, planned: nil) == [.duration, .load])
        #expect(WorkoutFigures.columns(.init(), planned: nil).isEmpty)
    }

    @Test("a column only the plan has a value in is kept, so planned values have somewhere to go")
    func plannedOnlyColumn() {
        let row = WorkoutFigures.Row(duration: "0:45:00")
        let planned = WorkoutFigures.Row(duration: "0:40:00", distance: "8 km", load: "50")
        #expect(WorkoutFigures.columns(row, planned: planned) == [.duration, .distance, .load])
    }
}
