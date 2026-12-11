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

    @Test func aChoiceIsOfThatActivityAlone() {
        let (types, _) = store()
        let first = UUID(), second = UUID()
        types.set(.winter, for: first)
        #expect(types.type(for: first) == .winter)
        #expect(types.type(for: second) == .automatic)
        types.set(.dark, for: second)
        #expect(types.type(for: first) == .winter)
        #expect(types.type(for: second) == .dark)
    }

    @Test func choosingAutomaticForgetsTheEntry() {
        let (types, defaults) = store()
        let id = UUID()
        types.set(.dark, for: id)
        types.set(.automatic, for: id)
        #expect(types.type(for: id) == .automatic)
        #expect((defaults.dictionary(forKey: ActivityMapTypes.storageKey) ?? [:]).isEmpty)
    }

    @Test func choicesAreKeptBetweenLaunches() {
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
