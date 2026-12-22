#if DEBUG
import Foundation
import TrainingCore

extension PlanningSession {
    /// A session on made-up data in memory, for trying the Mac app without iCloud: two months of runs,
    /// and plans around today, one of them missed and one done but not yet uploaded.
    public static func sample(today: Date = .now) -> PlanningSession {
        let session = PlanningSession {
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
            func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: today) ?? today }
            func run(_ offset: Int, minutes: Double, effort: Int) -> Activity {
                Activity(
                    source: .manual, sport: .running, start: day(offset), duration: minutes * 60,
                    distanceMeters: minutes * 180, perceivedExertion: effort
                )
            }
            // Two months of runs behind the plans, so the graph has a history.
            let history = stride(from: -64, through: -11, by: 2).map { run($0, minutes: $0 % 7 == 0 ? 80 : 40, effort: 4) }
            // Done and uploaded.
            let done = [-8: run(-8, minutes: 45, effort: 3), -6: run(-6, minutes: 50, effort: 7)]
            try await model.stores.activityStore.upsert(history + Array(done.values))
            try await model.stores.fitnessMetricsCacheStore?.markDirty(from: .distantPast)
            // `true` for a plan done: without a run above, it isn't uploaded yet.
            let schedule: [(Int, StructuredWorkout, Bool)] = [
                (-8, easy, true), (-6, intervals, true), (-4, easy, false), (-2, long, true), (0, easy, false),
                (2, intervals, false), (5, long, false), (7, easy, false), (9, intervals, false), (12, long, false)
            ]
            for (offset, workout, isDone) in schedule {
                try await model.add(
                    PlannedActivity(
                        workoutID: workout.id, date: day(offset),
                        expectedLoadOverride: workout.id == easy.id ? 50 : 110,
                        completedActivityID: isDone ? done[offset]?.id ?? UUID() : nil
                    ),
                    asOf: today
                )
            }
            try await model.add(
                Race(name: "Park 10K", date: calendar.startOfDay(for: day(6)), priority: .secondary, distanceMeters: 10_000),
                asOf: today
            )
            let marathon = Race(
                name: "Spring Marathon", date: calendar.startOfDay(for: day(100)), priority: .primary,
                distanceMeters: Race.marathonDistanceMeters, specificPhaseTarget: .pace(secondsPerKilometer: 300)
            )
            try await model.add(marathon, asOf: today)
            // A season towards the marathon for the plan in use, and an empty draft beside it.
            let season = CycleLayoutBuilder().layout(
                from: day(-24), to: marathon,
                macro: MacroTemplate(name: "Spring Marathon", mesoBlocks: [
                    .init(phase: .base, microCount: 8), .init(phase: .build, microCount: 6),
                    .init(phase: .peak, microCount: 2), .init(phase: .taper, microCount: 2)
                ]),
                meso: .threeToOne, athlete: model.athlete
            )
            try await model.add(season, asOf: today)
            try await model.createTrainingPlan(named: "Autumn Marathon", asOf: today)
            try await model.add(
                Race(name: "Autumn Half", date: calendar.startOfDay(for: day(-60)), priority: .tertiary, distanceMeters: 21_097.5),
                asOf: today
            )
            try await model.add(Goal(name: "Sub-20 5K", target: .time(sport: .running, distanceMeters: 5000, seconds: 1199)))
            try await model.add(
                Goal(name: "1500 km this year", target: .volume(sport: .running, measure: .distanceMeters, amount: 1_500_000, per: .year))
            )
            return model
        }
        #if os(macOS)
        session.server = .app()
        #endif
        return session
    }
}
#endif
