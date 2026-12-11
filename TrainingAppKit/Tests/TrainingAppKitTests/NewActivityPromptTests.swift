import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("New activities are asked about (IOS-146)")
struct NewActivityPromptTests {
    private let today = Date(timeIntervalSince1970: 1_800_000_000)

    private func make() -> (InMemoryStore, NewActivityPrompt, UserDefaults) {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store)
        let defaults = UserDefaults(suiteName: "NewActivityPromptTests.\(UUID().uuidString)")!
        let model = TrainingModel(stores: stores, athlete: .fixture())
        return (store, NewActivityPrompt(model: model, defaults: defaults), defaults)
    }

    private func activity(daysAgo: Double) -> Activity {
        Activity(source: .healthKit(UUID()), sport: .running, start: today.addingTimeInterval(-daysAgo * 86_400), duration: 1800)
    }

    @Test("the first look asks nothing, whatever history there is")
    func firstLook() async throws {
        let (store, prompt, _) = make()
        try await store.upsert([activity(daysAgo: 1)])
        await prompt.check(asOf: today)
        #expect(prompt.request == nil)
        await prompt.check(asOf: today)
        #expect(prompt.request == nil)
    }

    @Test("new ones of the last week come oldest first, once each")
    func queue() async throws {
        let (store, prompt, _) = make()
        await prompt.check(asOf: today.addingTimeInterval(-30 * 86_400))
        let tooOld = activity(daysAgo: 10), first = activity(daysAgo: 3), second = activity(daysAgo: 1)
        try await store.upsert([second, tooOld, first])

        await prompt.check(asOf: today)
        var request = try #require(prompt.request)
        #expect(request.id == first.id)
        #expect(request.title == "New Activity (1 of 2)")
        prompt.shown(request)

        prompt.request = nil
        await prompt.advance()
        request = try #require(prompt.request)
        #expect(request.id == second.id)
        #expect(request.title == "New Activity (2 of 2)")
        prompt.shown(request)

        prompt.request = nil
        await prompt.advance()
        await prompt.check(asOf: today)
        #expect(prompt.request == nil)
    }

    @Test("skip all leaves none to ask about")
    func skipAll() async throws {
        let (store, prompt, _) = make()
        await prompt.check(asOf: today.addingTimeInterval(-30 * 86_400))
        try await store.upsert([activity(daysAgo: 3), activity(daysAgo: 2), activity(daysAgo: 1)])
        await prompt.check(asOf: today)
        prompt.shown(try #require(prompt.request))
        await prompt.skipAll()
        #expect(prompt.request == nil)
        await prompt.check(asOf: today)
        #expect(prompt.request == nil)
    }
}
