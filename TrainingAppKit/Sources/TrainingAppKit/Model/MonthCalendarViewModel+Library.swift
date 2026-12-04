import Foundation
import Observation
import TrainingCore

/// The estimator behind the calendar's library: replaced by the refined one each time the library is
/// read, so that its loads agree with those of a new plan.
@Observable
@MainActor
final class LibraryEstimate {
    var estimator: any PlannedLoadEstimator = TRIMPPlanEstimator()
}

/// The workout library beside the Mac calendar (MAC-104): the workouts that can be planned, one of them
/// selected for the inspector, and planning one on a day.
extension MonthCalendarViewModel {
    /// Reads what the library says about each workout: its expected load and how it is planned.
    func reloadLibrary() async {
        libraryEstimate.estimator = await model.refinedEstimator()
        await library.reload()
    }

    /// The library's workouts matching `query`, grouped by sport; sports without a match are left out.
    func librarySections(matching query: String, asOf today: Date = .now) -> [WorkoutLibraryViewModel.SportSection] {
        let entries = library.entries(matching: query, asOf: today)
        var sports: [Sport] = []
        for entry in entries where !sports.contains(entry.template.sport) {
            sports.append(entry.template.sport)
        }
        return sports.map { sport in
            WorkoutLibraryViewModel.SportSection(sport: sport, entries: entries.filter { $0.template.sport == sport })
        }
    }

    func select(templateID: UUID) {
        deselect()
        selectedTemplateID = templateID
        requestInspector()
    }

    /// The selected workout of the library; `nil` without a selection, or when it left the library.
    func selectedTemplate(asOf today: Date = .now) -> WorkoutLibraryViewModel.Entry? {
        guard let id = selectedTemplateID else { return nil }
        return library.entries(asOf: today).first { $0.id == id }
    }

    /// Plans the library's workout with `templateID` on `day`: a new plan with that workout, to adjust and
    /// save in the inspector. One already being made moves to `day`, and takes this workout; it keeps its
    /// choices when it is of this workout already.
    func startPlanning(templateID: UUID, on day: Date, asOf today: Date = .now) async {
        guard canPlan(on: day, asOf: today), planDraft?.isSaving != true,
              library.templates.contains(where: { $0.id == templateID })
        else { return }
        // A draft only offers the workouts there were when it was started.
        if let draft = planDraft, !draft.templates.contains(where: { $0.id == templateID }) {
            planDraft = nil
        }
        await startPlanning(on: day, asOf: today)
        guard let draft = planDraft, draft.selectedTemplate?.id != templateID else { return }
        draft.selectedTemplate = draft.templates.first { $0.id == templateID }
    }

    /// What dropping `drag` on `day` would do, or `nil` if it can't be dropped there. A workout of the
    /// library is planned anew, which counts as copying it.
    func dropAction(_ drag: CalendarDrag, to day: Date, wantsCopy: Bool, asOf today: Date = .now) -> DropAction? {
        switch drag {
        case .plan(let id): dropAction(planID: id, to: day, wantsCopy: wantsCopy, asOf: today)
        case .template(let id):
            canPlan(on: day, asOf: today) && library.templates.contains { $0.id == id } ? .copy : nil
        }
    }

    /// Does what ``dropAction(_:to:wantsCopy:asOf:)`` says.
    func drop(_ drag: CalendarDrag, on day: Date, wantsCopy: Bool, asOf today: Date = .now) async {
        switch drag {
        case .plan(let id): await drop(planID: id, on: day, wantsCopy: wantsCopy, asOf: today)
        case .template(let id): await startPlanning(templateID: id, on: day, asOf: today)
        }
    }
}
