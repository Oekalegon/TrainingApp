import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Shoes (IOS-145)")
struct ShoesTests {
    private func makeModel() -> TrainingModel {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, shoeStore: store
        )
        return TrainingModel(stores: stores, athlete: .fixture())
    }

    @Test("a draft needs a name and a readable distance, and keeps the exact meters when untouched")
    func draft() throws {
        var draft = ShoeDraft(system: .metric)
        #expect(draft.build() == nil)
        draft.name = "Road"
        #expect(try #require(draft.build()).startingDistanceMeters == 0)
        draft.startingDistance = "12,5"
        #expect(try #require(draft.build()).startingDistanceMeters == 12_500)
        draft.startingDistance = "lots"
        #expect(draft.build() == nil)

        let shoe = Shoe(name: "Old", startingDistanceMeters: 1234.5678, addedDate: .distantPast, defaultKinds: [.trail])
        #expect(ShoeDraft(shoe, system: .imperial).build() == shoe)
    }

    @Test("pairs are listed by use with their distance, and retiring moves one")
    func listing() async throws {
        let model = makeModel()
        let viewModel = ShoesViewModel(model: model, system: .metric)
        var draft = viewModel.draft()
        draft.name = "Road"
        draft.startingDistance = "100"
        draft.defaultKinds = [.road, .indoor]
        #expect(await viewModel.save(draft))
        let shoe = try #require(viewModel.inUse.first)
        #expect(viewModel.distanceText(shoe) == "100 km")
        #expect(viewModel.defaultsText(shoe) == "Road, Treadmill and Indoor")

        #expect(await viewModel.retire(shoe))
        #expect(viewModel.inUse.isEmpty)
        #expect(viewModel.retired.map(\.name) == ["Road"])
        #expect(viewModel.defaultsText(viewModel.retired[0]) == nil)
        #expect(await viewModel.bringBack(viewModel.retired[0]))
        #expect(viewModel.inUse.count == 1)
    }

    @Test("brand and model name a pair without a nickname, and suggestions include the athlete's own")
    func brandAndModel() async throws {
        let viewModel = ShoesViewModel(model: makeModel(), system: .metric)
        var draft = viewModel.draft()
        draft.brand = "Homemade"
        draft.model = "Sandal"
        draft.version = " 2 "
        #expect(await viewModel.save(draft))
        #expect(viewModel.inUse.first?.displayName == "Homemade Sandal 2")
        #expect(viewModel.brands.contains("Homemade"))
        #expect(viewModel.brands.contains("Asics"))
        #expect(viewModel.models(of: "homemade") == ["Sandal"])
        #expect(viewModel.models(of: "asics").contains("Novablast"))
        #expect(viewModel.models(of: "Unknown").isEmpty)
    }

    @Test("typing completes from the start of a name or a later word, and stops at a full value")
    func completions() {
        let brands = ShoeCatalog.brands(own: [Shoe(brand: "Salming")])
        #expect(ShoeCatalog.completions(of: "sal", in: brands) == ["Salming", "Salomon"])
        #expect(ShoeCatalog.completions(of: "bal", in: brands) == ["New Balance"])
        #expect(ShoeCatalog.completions(of: "NNormal", in: brands).isEmpty)
        #expect(ShoeCatalog.completions(of: "", in: brands).isEmpty)
        #expect(ShoeCatalog.completions(of: "jarv", in: ShoeCatalog.models(of: "Icebug", own: [])) == ["Järv"])
    }

    @Test("an edit drops the shoes for a sport done without them")
    func editSport() {
        let activity = Activity(source: .manual, sport: .running, start: .now, duration: 60, shoeID: UUID())
        var edit = ActivityEdit(activity)
        #expect(edit.shoeID == activity.shoeID)
        edit.select(.walking)
        #expect(edit.shoeID == activity.shoeID)
        edit.select(.cycling)
        #expect(edit.shoeID == nil)
    }
}
