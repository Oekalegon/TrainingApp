#if os(macOS)
import Foundation
import Observation
import TrainingCore
import TrainingTools

/// The one draft Claude works in while the server is on (KIT-20). Nothing in it reaches the stores until the athlete
/// approves it; switching the server off or quitting drops it.
@Observable
@MainActor
final class DraftSession {
    /// What there is to approve; `nil` while nothing is drafted.
    private(set) var review: DraftReview?
    private var sandbox: PlanSandbox?
    private var making: Task<PlanSandbox, any Error>?
    /// How often a draft was dropped, so that a sandbox still being made then isn't kept.
    private var discards = 0

    /// The sandbox a tool call works in: the draft, or a fresh snapshot while nothing is drafted.
    ///
    /// - Parameters:
    ///   - stores: The committed stores, with the profile the app runs on.
    ///   - today: The day the call treats as today.
    /// - Throws: ``PlanSandboxError/closed`` if the draft was discarded while this read, or what reading the stores throws.
    func sandbox(on stores: StoreSet, today: Date) async throws -> PlanSandbox {
        let discardsBefore = discards
        let day: TimeInterval = 86_400
        // Far enough ahead that a new plan's copy of the current one leaves nothing out.
        let range = today.addingTimeInterval(-365 * day)...today.addingTimeInterval(730 * day)
        let races = try await stores.raceStore.races(in: today...range.upperBound)
        guard discards == discardsBefore else { throw PlanSandboxError.closed }
        if let sandbox {
            try await sandbox.refreshIfUnchanged(from: stores, range: range, races: races)
            return sandbox
        }
        // Calls that arrive together share one sandbox, or one of them would draft into a lost one.
        let task = making ?? Task { try await PlanSandbox(snapshotOf: stores, range: range, races: races) }
        making = task
        defer { if making == task { making = nil } }
        let made = try await task.value
        guard discards == discardsBefore else { throw PlanSandboxError.closed }
        if sandbox == nil { sandbox = made }
        return sandbox ?? made
    }

    /// Reads the draft again, after a tool call.
    ///
    /// - Parameter model: The model the app shows, for the current plan's name and the time zone.
    func update(on model: TrainingModel?) async {
        guard let sandbox, let model else { return }
        let diff = await sandbox.diff()
        let library = await sandbox.workouts
        // Discarded or approved while this read.
        guard self.sandbox === sandbox else { return }
        // Calls that finish together can read out of order.
        if let review, diff.revision < review.revision { return }
        review = diff.isEmpty
            ? nil
            : DraftReview(
                diff: diff, library: library, currentPlanName: model.activeTrainingPlan?.name,
                timeZone: model.athlete.timeZone,
                courseNames: Dictionary(model.courses.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first }))
    }

    /// Writes the draft the athlete reviewed to the stores; the caller then reloads what it shows.
    ///
    /// - Parameters:
    ///   - revision: The ``DraftReview/revision`` that was shown.
    ///   - model: The model whose stores are written.
    ///   - today: The day a replaced plan is cancelled on.
    /// - Throws: What ``PlanSandbox/commit(to:expectedRevision:today:)`` throws; the draft is then kept.
    func approve(revision: Int, on model: TrainingModel, today: Date = .now) async throws {
        guard let sandbox else { throw PlanSandboxError.closed }
        do {
            try await sandbox.commit(to: model.stores, expectedRevision: revision, today: today)
        } catch {
            await update(on: model)
            throw error
        }
        guard self.sandbox === sandbox else { return }
        self.sandbox = nil
        review = nil
    }

    /// Drops the draft. A call still working on it is refused.
    func discard() async {
        let dropped = sandbox
        discards += 1
        making = nil
        sandbox = nil
        review = nil
        await dropped?.close()
    }
}
#endif
