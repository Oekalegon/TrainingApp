import Foundation

/// Something that can run a fresh HealthKit import against the app's `TrainingModel`.
///
/// A narrow seam between `MicroCycleViewModel` and `TrainingAppEnvironment`'s concrete HealthKit/
/// CloudKit wiring, so `MicroCycleViewModel` stays testable against `InMemoryStore` — a test substitutes
/// a stub conforming to this instead of needing real HealthKit/CloudKit (design doc §4).
@MainActor
public protocol ActivityRefreshing {
    /// Runs one `TrainingModel.importActivities(from:asOf:)` cycle.
    func refreshActivities(asOf today: Date) async throws

    /// Runs one `TrainingModel.resyncActivities(from:asOf:)` cycle — a full re-import rather than
    /// an incremental one, for the athlete screen's "Force Full Resync" action (design doc §2.3).
    func resyncActivities(asOf today: Date) async throws

    /// Requests whatever permission the underlying source needs before ``refreshActivities(asOf:)``
    /// can return real data — e.g. the HealthKit read-authorization prompt, for the empty-state
    /// "Connect Health data" button (design doc §2.1).
    func requestAuthorization() async throws

    /// Whether the athlete has not been asked about distance and speed yet (MVP2-146): an install that
    /// connected Health before the app began reading them has never been asked, and nothing else would
    /// ask. A step's distance and pace, and the pace chart, need them. `false` once the question has been answered, whatever the
    /// answer was.
    func hasUnansweredDistanceAccess() async -> Bool

    /// Whether the athlete has not been asked about workout routes yet (MAC-108): every install that
    /// connected Health before the app read routes. `false` once answered, whatever the answer was.
    func hasUnansweredRouteAccess() async -> Bool

    /// Reads the routes of earlier workouts again, also those already found to have none: after the
    /// athlete was asked about routes (MAC-108), so a route that is now allowed is read.
    func readRoutesAgain() async

    /// Whether the athlete has not been asked about step counts and cycling cadence yet (IOS-127), or about running
    /// dynamics and power (IOS-129, IOS-128), or about body mass (IOS-188): every install that connected Health before the app read them. `false`
    /// once answered, whatever the answer was.
    func hasUnansweredSeriesAccess() async -> Bool

    /// Reads the cadence of earlier workouts, after the athlete was asked about step counts and cycling cadence.
    func readSeriesAgain() async
}

extension ActivityRefreshing {
    /// Sources that can't have unanswered permissions (tests, previews) report none.
    public func hasUnansweredDistanceAccess() async -> Bool { false }
    public func hasUnansweredRouteAccess() async -> Bool { false }
    /// Sources without routes have nothing to read.
    public func readRoutesAgain() async {}
    public func hasUnansweredSeriesAccess() async -> Bool { false }
    public func readSeriesAgain() async {}
}
