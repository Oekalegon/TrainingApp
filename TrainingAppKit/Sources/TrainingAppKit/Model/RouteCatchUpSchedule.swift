import Foundation
import TrainingCore

/// When the app's background route catch-up (MAC-108) runs another pass. Kept apart from
/// `TrainingAppEnvironment`, which needs HealthKit, so that the rule can be tested.
enum RouteCatchUpSchedule {
    /// Workouts per pass: small enough that an import never waits long behind one.
    static let batch = 50

    /// Whether another pass follows `result`: not after a failed pass (`nil`), nor when nothing is left,
    /// nor when a pass neither found a route nor ruled one out, as when every read failed (Health is
    /// locked with the phone): the next import tries again.
    static func continues(after result: RouteCatchUpResult?) -> Bool {
        guard let result else { return false }
        return !result.isComplete && result.routesSaved + result.checkedWithoutRoute > 0
    }
}
