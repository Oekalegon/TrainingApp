import Foundation
import TrainingCore

/// The athlete's own workouts, made, changed, copied and deleted from the Mac calendar's library
/// (MAC-104). The builder is a sheet that saves with a button, as on the iPhone; a built-in workout can
/// only be copied.
extension MonthCalendarViewModel {
    /// Opens the builder on a new workout.
    func newTemplate() {
        openBuilder(library.makeEditorForNewTemplate())
    }

    /// Opens the builder on one of the athlete's own workouts; nothing for a built-in or unknown one.
    func editTemplate(id: UUID) {
        guard let entry = library.entry(templateID: id, asOf: now()), entry.isCustom else { return }
        openBuilder(library.makeEditor(for: entry.template))
    }

    /// Opens the builder on a copy of any workout, added when saved.
    func duplicateTemplate(id: UUID) {
        guard let entry = library.entry(templateID: id, asOf: now()) else { return }
        openBuilder(library.makeEditorDuplicating(entry.template))
    }

    private func openBuilder(_ editor: WorkoutTemplateEditorViewModel) {
        // One at a time: a second request doesn't replace what is being built.
        guard templateEditor == nil else { return }
        let id = editor.draft.id
        editor.onSaved = { [weak self] in
            guard let self else { return }
            // The saved workout is shown, and its figures read again.
            select(templateID: id)
            Task { await self.reloadLibrary() }
        }
        templateEditor = editor
    }

    /// Asks to delete one of the athlete's own workouts; the view confirms, since this isn't undone.
    func askToDeleteTemplate(id: UUID) {
        guard let entry = library.entry(templateID: id, asOf: now()), entry.isCustom else { return }
        templateToDelete = entry
    }

    /// Deletes one of the athlete's own workouts. Plans already made from it keep it.
    func deleteTemplate(id: UUID) async {
        guard await library.deleteTemplate(id: id) != nil else {
            errorMessage = library.actionError
            return
        }
        if selectedTemplateID == id { deselect() }
        await reloadLibrary()
    }
}
