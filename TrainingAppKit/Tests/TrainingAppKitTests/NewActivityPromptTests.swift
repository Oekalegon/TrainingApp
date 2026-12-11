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

    @Test("calendar placeholders aren't asked about, and one deleted while waiting is passed over")
    func leftOut() async throws {
        let (store, prompt, _) = make()
        await prompt.check(asOf: today.addingTimeInterval(-30 * 86_400))
        var placeholder = activity(daysAgo: 3)
        placeholder.isCalendarImport = true
        let first = activity(daysAgo: 2), deleted = activity(daysAgo: 1)
        try await store.upsert([placeholder, first, deleted])
        await prompt.check(asOf: today)
        #expect(prompt.request?.id == first.id)
        #expect(prompt.request?.total == 2)

        try await store.deleteActivity(id: deleted.id)
        prompt.request = nil
        await prompt.advance()
        #expect(prompt.request == nil)
    }

    @Test("joining two that were asked about asks nothing")
    func joined() async throws {
        let (store, prompt, defaults) = make()
        await prompt.check(asOf: today.addingTimeInterval(-30 * 86_400))
        let first = activity(daysAgo: 1)
        let second = Activity(
            source: .healthKit(UUID()), sport: .running, start: first.start.addingTimeInterval(1860), duration: 600)
        try await store.upsert([first, second])
        await prompt.check(asOf: today)
        prompt.shown(try #require(prompt.request))
        prompt.request = nil
        await prompt.advance()
        prompt.shown(try #require(prompt.request))
        prompt.request = nil

        let model = TrainingModel(
            stores: StoreSet(
                activityStore: store, planStore: store, workoutStore: store,
                cycleStore: store, raceStore: store, athleteStore: store),
            athlete: .fixture())
        _ = try #require(try await model.joinActivities(first.id, second.id, asOf: today))
        let next = NewActivityPrompt(model: model, defaults: defaults)
        await next.check(asOf: today)
        #expect(next.request == nil)
    }

    @Test("the summary names the day, distance and duration, and no distance when there is none")
    func summary() throws {
        let zone = try #require(TimeZone(identifier: "UTC"))
        var run = activity(daysAgo: 1)
        let locale = Locale(identifier: "en_GB")
        let without = NewActivityPrompt.summary(of: run, timeZone: zone, distanceSystem: .metric, locale: locale)
        #expect(without.hasSuffix(" · 30:00"))
        #expect(without.components(separatedBy: " · ").count == 2)
        run.distanceMeters = 5200
        let with = NewActivityPrompt.summary(of: run, timeZone: zone, distanceSystem: .metric, locale: locale)
        #expect(with.components(separatedBy: " · ").count == 3)
        #expect(with.contains("km"))
    }
}
