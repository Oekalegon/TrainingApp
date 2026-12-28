import Foundation
import TrainingCore

/// The runs ``PlanEvaluator``'s longest-run rule compares (MVP5-140): those done before a day, from the activity list, and the
/// planned ones not yet done. Shared by the Mac's issue list (``PlanIssueFinder``) and the planned-workout sheet, so both
/// check a run against the same earlier runs. A run counts as recovery only if every plan of its day, of any sport, is a
/// recovery run (KIT-41).
enum PlanRunSessions {
    /// The sessions of the running workouts among `done` (each as easy, its whole duration) from `since` to before `start`, and
    /// of the running workouts of `planned`, as their workouts describe them.
    ///
    /// - Parameters:
    ///   - done: Completed activities; only runs between `since` and `start` count.
    ///   - planned: Plans to count; a plan whose workout is missing or not a run is left out.
    ///   - dayPlans: Every plan of the days concerned, of every sport and done or not, which decides the recovery days.
    ///   - workouts: The plans' workouts by id.
    ///   - since: The first moment a completed run counts from.
    ///   - start: The moment completed runs stop counting (the first planned day).
    ///   - athlete: For the planned workouts' intensities.
    ///   - calendar: The athlete's calendar, for the days.
    static func runs(
        done: [ActivityListItem], planned: [PlannedActivity], dayPlans: [PlannedActivity], workouts: [UUID: StructuredWorkout],
        since: Date, before start: Date, athlete: AthleteProfile, calendar: Calendar
    ) -> [PlanSession] {
        let recent = done
            .filter { $0.sport == .running && $0.start >= since && $0.start < start }
            .map { PlanSession(day: calendar.startOfDay(for: $0.start), seconds: $0.duration, intensity: .low, speed: .slow) }
        let classifier = PlannedIntensityClassifier()
        let coming = planned.compactMap { plan -> PlanSession? in
            guard let workout = workouts[plan.workoutID], workout.sport == .running else { return nil }
            return classifier.session(on: calendar.startOfDay(for: plan.date), for: workout, athlete: athlete)
        }
        let recoveryDays = PlanSession.recoveryDays(of: dayPlans, workouts: workouts, calendar: calendar)
        return (recent + coming).map { $0.markingRecovery(on: recoveryDays) }
    }
}
