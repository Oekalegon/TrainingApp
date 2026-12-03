#if DEBUG
import Foundation
import TrainingCore

extension PlanningSession {
    /// A session on made-up plans in memory, for trying the Mac app without iCloud: a few weeks of
    /// runs, one missed and one done but not yet uploaded.
    public static func sample(today: Date = .now) -> PlanningSession {
        PlanningSession {
            let (model, _) = try await TrainingAppEnvironment.openModel(cloudKitDatabase: .none, isStoredInMemoryOnly: true)
            let easy = StructuredWorkout(
                name: "Easy run", sport: .running,
                blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(2700), target: .heartRateZone(2))])]
            )
            let intervals = StructuredWorkout(
                name: "Intervals", sport: .running,
                blocks: [
                    WorkoutBlock(steps: [WorkoutStep(kind: .warmup, goal: .time(600), target: .heartRateZone(2))]),
                    WorkoutBlock(
                        steps: [
                            WorkoutStep(kind: .work, goal: .distance(800), target: .heartRateZone(4)),
                            WorkoutStep(kind: .recovery, goal: .time(120), target: .heartRateZone(1))
                        ],
                        repetitions: 6
                    ),
                    WorkoutBlock(steps: [WorkoutStep(kind: .cooldown, goal: .time(600), target: .heartRateZone(1))])
                ]
            )
            let long = StructuredWorkout(
                name: "Long run", sport: .running,
                blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .distance(18_000), target: .heartRateZone(2))])]
            )
            try await model.add(easy, asOf: today)
            try await model.add(intervals, asOf: today)
            try await model.add(long, asOf: today)
            let calendar = Calendar.current
            let schedule: [(Int, StructuredWorkout, Bool)] = [
                (-8, easy, true), (-6, intervals, false), (-2, long, true), (0, easy, false), (2, intervals, false),
                (5, long, false), (7, easy, false), (9, intervals, false), (12, long, false)
            ]
            for (offset, workout, isDone) in schedule {
                guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
                try await model.add(
                    PlannedActivity(workoutID: workout.id, date: date, completedActivityID: isDone ? UUID() : nil),
                    asOf: today
                )
            }
            return model
        }
    }
}
#endif
