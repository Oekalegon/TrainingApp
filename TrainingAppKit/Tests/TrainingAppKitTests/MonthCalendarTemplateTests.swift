import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@MainActor
@Suite("Workout builder from the Mac calendar (MAC-104)")
struct MonthCalendarTemplateTests {
    private func makeViewModel() async -> MonthCalendarViewModel {
        let store = InMemoryStore()
        let stores = StoreSet(
            activityStore: store, planStore: store, workoutStore: store,
            cycleStore: store, raceStore: store, athleteStore: store, templateStore: store, trainingPlanStore: store
        )
        let model = TrainingModel(stores: stores, athlete: .fixture())
        let viewModel = MonthCalendarViewModel(model: model)
        await viewModel.load()
        return viewModel
    }

    /// A new workout with a work step, saved through the builder.
    private func makeWorkout(_ viewModel: MonthCalendarViewModel, name: String = "Hills") async throws -> UUID {
        viewModel.newTemplate()
        let editor = try #require(viewModel.templateEditor)
        editor.draft.name = name
        editor.addBlock()
        #expect(await editor.save())
        viewModel.templateEditor = nil
        return editor.draft.id
    }

    @Test("A saved new workout is in the library and selected")
    func new() async throws {
        let viewModel = await makeViewModel()
        let id = try await makeWorkout(viewModel)

        #expect(viewModel.selectedTemplateID == id)
        #expect(viewModel.selectedTemplate()?.template.name == "Hills")
        #expect(viewModel.selectedTemplate()?.isCustom == true)
    }

    @Test("One builder at a time")
    func oneBuilder() async throws {
        let viewModel = await makeViewModel()
        viewModel.newTemplate()
        let first = try #require(viewModel.templateEditor)
        viewModel.duplicateTemplate(id: BuiltInWorkoutTemplates.easyRun.id)

        #expect(viewModel.templateEditor === first)
    }

    @Test("Editing replaces the athlete's own workout")
    func edit() async throws {
        let viewModel = await makeViewModel()
        let id = try await makeWorkout(viewModel)
        viewModel.editTemplate(id: id)
        let editor = try #require(viewModel.templateEditor)
        #expect(!editor.isNew)
        editor.draft.name = "Long Hills"
        #expect(await editor.save())

        #expect(viewModel.selectedTemplate()?.template.name == "Long Hills")
        #expect(viewModel.librarySections(matching: "Hills").flatMap(\.entries).filter(\.isCustom).count == 1)
    }

    @Test("A built-in workout is copied, never changed or deleted")
    func builtIn() async throws {
        let viewModel = await makeViewModel()
        let id = BuiltInWorkoutTemplates.easyRun.id
        viewModel.editTemplate(id: id)
        viewModel.askToDeleteTemplate(id: id)
        #expect(viewModel.templateEditor == nil)
        #expect(viewModel.templateToDelete == nil)

        viewModel.duplicateTemplate(id: id)
        let editor = try #require(viewModel.templateEditor)
        #expect(editor.isNew)
        #expect(await editor.save())
        #expect(viewModel.selectedTemplateID == editor.draft.id)
        #expect(editor.draft.id != id)
    }

    @Test("Deleting asks first, then takes the workout and its selection away")
    func delete() async throws {
        let viewModel = await makeViewModel()
        let id = try await makeWorkout(viewModel)
        viewModel.askToDeleteTemplate(id: id)
        #expect(viewModel.templateToDelete?.id == id)
        #expect(viewModel.library.entry(templateID: id, asOf: .now) != nil)

        await viewModel.deleteTemplate(id: id)

        #expect(viewModel.library.entry(templateID: id, asOf: .now) == nil)
        #expect(viewModel.selectedTemplateID == nil)
        #expect(viewModel.errorMessage == nil)
    }

    @Test("Removing a workout altogether clears the undo history; archiving one keeps it", arguments: [false, true])
    func deleteAndUndo(isPlanned: Bool) async throws {
        let viewModel = await makeViewModel()
        let id = try await makeWorkout(viewModel)
        let undoManager = UndoManager()
        undoManager.groupsByEvent = false
        viewModel.undoManager = undoManager
        #expect(await viewModel.plan(templateID: isPlanned ? id : BuiltInWorkoutTemplates.easyRun.id, on: .now))
        #expect(undoManager.canUndo)

        await viewModel.deleteTemplate(id: id)

        #expect(undoManager.canUndo == isPlanned)
    }

    @Test("A move among the movable steps is offered only where it moves something")
    func canMove() {
        var draft = WorkoutTemplateDraft.starter()
        let first = WorkoutTemplateDraft.Block(steps: [.standard])
        let second = WorkoutTemplateDraft.Block(steps: [.standard], repetitions: .fixed(3))
        draft.blocks.insert(contentsOf: [first, second], at: draft.insertionIndex)

        #expect(!draft.canMoveBlock(id: first.id, by: -1))
        #expect(draft.canMoveBlock(id: first.id, by: 1))
        #expect(!draft.canMoveBlock(id: second.id, by: 1))
        #expect(!draft.canMoveBlock(id: draft.blocks[0].id, by: 1))
        #expect(!first.isGroup && second.isGroup)
    }

    @Test("A deleted workout that is planned stays with its plan")
    func deletePlanned() async throws {
        let viewModel = await makeViewModel()
        let id = try await makeWorkout(viewModel)
        #expect(await viewModel.plan(templateID: id, on: .now))

        await viewModel.deleteTemplate(id: id)

        #expect(viewModel.library.entry(templateID: id, asOf: .now) == nil)
        #expect(viewModel.weeks().flatMap(\.days).flatMap(\.entries).count == 1)
    }
}
