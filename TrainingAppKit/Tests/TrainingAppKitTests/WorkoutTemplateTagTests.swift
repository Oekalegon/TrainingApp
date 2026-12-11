import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("Workout template tags (IOS-148)")
struct WorkoutTemplateTagTests {
    @Test("the session type's tag shows until the athlete changes the tags")
    func defaultTag() {
        var draft = WorkoutTemplateDraft.blank()
        #expect(draft.shownTags == [.workout])
        #expect(draft.tags == nil)
        draft.sessionType = .long
        #expect(draft.shownTags == [.longRun])

        draft.toggle(.race)
        #expect(draft.tags == [.race, .longRun])
        draft.toggle(.race)
        // Back at the session type's tag, so no choice is stored.
        #expect(draft.tags == nil)
        draft.toggle(.longRun)
        #expect(draft.tags == [])
        #expect(draft.shownTags == [])
    }

    @Test("a template keeps its tags through a draft")
    func roundTrip() throws {
        var draft = WorkoutTemplateDraft.blank()
        draft.name = "Sunday"
        draft.toggle(.longRun)
        draft.toggle(.workout)
        let template = try #require(draft.build())
        #expect(template.tags == [.longRun])
        #expect(WorkoutTemplateDraft(template).tags == [.longRun])
        #expect(WorkoutTemplateDraft(template, duplicating: true).tags == [.longRun])
    }
}
