import Foundation
import Testing

@testable import TrainingAppKit

@Suite("The map type of each activity (IOS-149)")
struct ActivityMapTypesTests {
    private func store(_ name: String = UUID().uuidString) -> (ActivityMapTypes, UserDefaults) {
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return (ActivityMapTypes(defaults: defaults), defaults)
    }

    @Test func anActivityWithoutAChoiceIsAutomatic() {
        #expect(store().0.type(for: UUID()) == .automatic)
    }

    @Test @MainActor func aChoiceIsOfThatActivityAlone() {
        let (types, _) = store()
        let first = UUID(), second = UUID()
        types.set(.winter, for: first)
        #expect(types.type(for: first) == .winter)
        #expect(types.type(for: second) == .automatic)
        types.set(.dark, for: second)
        #expect(types.type(for: first) == .winter)
        #expect(types.type(for: second) == .dark)
    }

    @Test @MainActor func choosingAutomaticWinsOverTheSavedLook() {
        let (types, _) = store()
        let id = UUID()
        types.set(.automatic, for: id)
        #expect(types.type(for: id, saved: "dark") == .automatic)
    }

    @Test func theSavedLookCountsWithoutAChoiceHere() {
        #expect(store().0.type(for: UUID(), saved: "winter") == .winter)
    }

    @Test @MainActor func aChoiceIsSavedWithTheActivity() {
        let (types, _) = store()
        let id = UUID()
        var saved: [UUID: MapType] = [:]
        types.save = { saved[$0] = $1 }
        types.set(.dark, for: id)
        #expect(saved == [id: .dark])
    }

    @Test func forgettingAnActivityRemovesItsEntry() async {
        let (types, defaults) = store()
        let id = UUID()
        await types.set(.dark, for: id)
        types.forget(id)
        #expect(types.type(for: id) == .automatic)
        #expect((defaults.dictionary(forKey: ActivityMapTypes.storageKey) ?? [:]).isEmpty)
    }

    @Test @MainActor func choicesOnTheDeviceAreMovedToTheActivitiesOnce() async {
        let (types, _) = store()
        let first = UUID(), second = UUID()
        types.set(.winter, for: first)
        types.set(.automatic, for: second)
        var moved: [UUID: MapType] = [:]
        var succeeds = false
        await types.moveChoicesToActivities { moved[$0] = $1; return succeeds }
        // Automatic too: it wins over a look the activity was saved with before.
        #expect(moved == [first: .winter, second: .automatic])
        moved = [:]
        succeeds = true
        await types.moveChoicesToActivities { moved[$0] = $1; return succeeds }
        #expect(moved == [first: .winter, second: .automatic])
        moved = [:]
        await types.moveChoicesToActivities { moved[$0] = $1; return true }
        #expect(moved.isEmpty)
    }

    @Test @MainActor func aChoiceThatCouldNotBeSavedIsSavedAgainAtTheNextMove() async {
        let (types, _) = store()
        let id = UUID()
        types.set(.dark, for: id)
        await types.moveChoicesToActivities { _, _ in true }
        types.needsSavingAgain()
        var moved: [UUID: MapType] = [:]
        await types.moveChoicesToActivities { moved[$0] = $1; return true }
        #expect(moved == [id: .dark])
    }

    @Test @MainActor func choicesAreKeptBetweenLaunches() {
        let name = UUID().uuidString
        let (types, defaults) = store(name)
        let id = UUID()
        types.set(.dark, for: id)
        #expect(ActivityMapTypes(defaults: defaults).type(for: id) == .dark)
    }

    @Test func aSavedValueNoLongerATypeCountsAsNone() {
        let name = UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        let id = UUID()
        defaults.set([id.uuidString: "sepia"], forKey: ActivityMapTypes.storageKey)
        #expect(ActivityMapTypes(defaults: defaults).type(for: id) == .automatic)
    }
}
