import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Template hierarchy: sport, kind, folder (MVP2-162)")
struct TemplateHierarchyTests {
    private func makeModel() async -> TrainingModel {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, templateStore: store
        )
        let athlete = AthleteProfile.fixture(timeZoneIdentifier: "UTC", restingHeartRateBPM: 50, maxHeartRateBPM: 190)
        try? await store.save(athlete)
        return TrainingModel(stores: stores, athlete: athlete)
    }

    private func folders() -> TemplateFolders {
        TemplateFolders(defaults: UserDefaults(suiteName: "TemplateHierarchyTests-\(UUID().uuidString)")!)
    }

    private func makeLibrary(_ model: TrainingModel, folders: TemplateFolders) -> WorkoutLibraryViewModel {
        let library = WorkoutLibraryViewModel(model: model, scheduler: { nil }, builtInFolders: folders)
        library.distanceSystem = .metric
        return library
    }

    private func custom(_ name: String, type: SessionType? = .interval, folder: String? = nil) -> WorkoutTemplate {
        WorkoutTemplate(
            name: name, sport: .running, parameters: [],
            blocks: [TemplateBlock(steps: [TemplateStep(kind: .work, goal: .time(.fixed(1800)), target: .heartRateZone(2))])],
            sessionType: type, folder: folder
        )
    }

    @Test("a sport's kinds are in their order, and only those with templates")
    func kindsInOrder() async {
        let model = await makeModel()
        let library = makeLibrary(model, folders: folders())
        let running = library.sections().first { $0.sport == .running }!
        let kinds = running.kinds.map(\.kind)
        #expect(kinds == kinds.sorted())
        #expect(!kinds.contains(.other))
        #expect(running.kinds.reduce(0) { $0 + $1.count } == running.entries.count)
    }

    @Test("folders come first by name, then the templates in none by name")
    func foldersThenTemplates() async throws {
        let model = await makeModel()
        let library = makeLibrary(model, folders: folders())
        try await model.add(custom("Zeta", folder: "Track"))
        try await model.add(custom("Beta", folder: "Track"))
        try await model.add(custom("Gamma", folder: "Fartlek"))
        try await model.add(custom("Alpha"))

        let intervals = try #require(library.kindSection(sport: .running, kind: .interval))
        #expect(intervals.folders.map(\.name) == ["Fartlek", "Track"])
        #expect(intervals.folders[1].entries.map(\.template.name) == ["Beta", "Zeta"])
        #expect(intervals.entries.map(\.template.name).contains("Alpha"))
        #expect(intervals.entries.map(\.template.name) == intervals.entries.map(\.template.name).sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        })
        #expect(library.folderNames(sport: .running, kind: .interval) == ["Fartlek", "Track"])
        #expect(library.folderNames(sport: .running, kind: .easy).isEmpty)
    }

    @Test("filing a custom template saves it with its folder; taking it out clears it")
    func fileCustom() async throws {
        let model = await makeModel()
        let library = makeLibrary(model, folders: folders())
        let template = custom("Mine")
        try await model.add(template)

        #expect(await library.setFolder("  Hard days ", forTemplate: template.id))
        #expect(model.activeTemplates.first { $0.id == template.id }?.folder == "Hard days")
        #expect(library.entry(templateID: template.id)?.folder == "Hard days")
        #expect(await library.setFolder(nil, forTemplate: template.id))
        #expect(model.activeTemplates.first { $0.id == template.id }?.folder == nil)
    }

    @Test("a built-in template is filed on the device, not in the template")
    func fileBuiltIn() async throws {
        let model = await makeModel()
        let store = folders()
        let library = makeLibrary(model, folders: store)
        let builtIn = try #require(BuiltInWorkoutTemplates.all.first)

        #expect(await library.setFolder("Favourites", forTemplate: builtIn.id))
        #expect(store.folder(forTemplate: builtIn.id) == "Favourites")
        #expect(library.entry(templateID: builtIn.id)?.folder == "Favourites")
        #expect(library.kindSection(sport: builtIn.sport, kind: builtIn.kind)?.folders.map(\.name) == ["Favourites"])
        #expect(model.activeTemplates.isEmpty)
        #expect(!(await library.setFolder("X", forTemplate: UUID())))
    }

    @Test("renaming a folder moves every template in it; a blank name empties it")
    func rename() async throws {
        let model = await makeModel()
        let store = folders()
        let library = makeLibrary(model, folders: store)
        try await model.add(custom("A", folder: "Old"))
        try await model.add(custom("B", folder: "Old"))
        try await model.add(custom("C", folder: "Other"))

        #expect(await library.renameFolder("Old", to: "New", sport: .running, kind: .interval))
        var section = try #require(library.kindSection(sport: .running, kind: .interval))
        #expect(section.folders.map(\.name) == ["New", "Other"])
        #expect(section.folders[0].entries.map(\.template.name) == ["A", "B"])

        #expect(await library.renameFolder("New", to: " ", sport: .running, kind: .interval))
        section = try #require(library.kindSection(sport: .running, kind: .interval))
        #expect(section.folders.map(\.name) == ["Other"])
        #expect(!(await library.renameFolder("Missing", to: "X", sport: .running, kind: .interval)))
    }

    @Test("the pickers' tree has the same levels as the library")
    func pickerTree() throws {
        let store = folders()
        let builtIn = try #require(BuiltInWorkoutTemplates.all.first)
        store.set("Picked", forTemplate: builtIn.id)
        let mine = custom("Mine", folder: "Track")
        let tree = TemplateTree(BuiltInWorkoutTemplates.all + [mine], builtInFolders: store)

        let running = try #require(tree.sports.first { $0.sport == .running })
        #expect(running.kinds.map(\.kind) == running.kinds.map(\.kind).sorted())
        let intervals = try #require(running.kinds.first { $0.kind == .interval })
        #expect(intervals.folders.map(\.name).contains("Track"))
        let builtInKind = try #require(tree.sports.first { $0.sport == builtIn.sport }?.kinds.first { $0.kind == builtIn.kind })
        #expect(builtInKind.folders.first { $0.name == "Picked" }?.templates == [builtIn])
        #expect(!builtInKind.templates.contains(builtIn))
        let count = tree.sports.flatMap(\.kinds).reduce(0) { $0 + $1.templates.count + $1.folders.reduce(0) { $0 + $1.templates.count } }
        #expect(count == BuiltInWorkoutTemplates.all.count + 1)
    }

    @Test("the editor keeps the folder, offers the folders of the draft's kind, and saves it")
    func editorFolder() async throws {
        let model = await makeModel()
        let template = custom("Mine", folder: "Track")
        try await model.add(template)
        try await model.add(custom("Other", folder: "Fartlek"))
        try await model.add(custom("Easy", type: .easy, folder: "Slow"))

        let library = makeLibrary(model, folders: folders())
        let editor = library.makeEditor(for: template)
        #expect(editor.draft.folder == "Track")
        #expect(editor.folderNames(builtInFolders: folders()) == ["Fartlek", "Track"])
        #expect(WorkoutTemplateDraft(template, duplicating: true).folder == "Track")

        editor.draft.folder = "Fartlek"
        #expect(editor.draft.buildUnchecked().folder == "Fartlek")
    }
}
