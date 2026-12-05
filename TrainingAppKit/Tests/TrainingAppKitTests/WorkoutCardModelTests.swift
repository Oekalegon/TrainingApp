import Foundation
import Testing
import TrainingCore
@testable import TrainingAppKit

@Suite("Workout card (IOS-105)")
struct WorkoutCardModelTests {
    private let locale = Locale(identifier: "en_GB")
    private let utc = TimeZone(identifier: "UTC")!
    /// 22:13 UTC.
    private let start = Date(timeIntervalSince1970: 1_700_000_000)

    private func activity() -> Activity {
        Activity(source: .manual, sport: .running, start: start, duration: 3000, distanceMeters: 9000)
    }

    private func content(
        title: String? = nil, load: Double? = 42, estimated: Bool = false, overlap: OverlapRecommendation? = nil,
        planned: MicroCycleViewModel.LinkedPlanExpectation? = nil
    ) -> MicroCycleViewModel.ActivityCardContent {
        .init(
            title: title ?? Sport.running.displayName, trainingLoad: load, isTrainingLoadEstimated: estimated,
            overlapWarning: overlap, intensity: nil, planned: planned
        )
    }

    private func done(
        _ content: MicroCycleViewModel.ActivityCardContent, in timeZone: TimeZone? = nil
    ) -> WorkoutCardModel {
        .done(activity(), content: content, timeZone: timeZone ?? utc, locale: locale)
    }

    private func plannedContent(
        isMissed: Bool = false, watch: MicroCycleViewModel.PlannedWatchStatus? = nil
    ) -> MicroCycleViewModel.PlannedCardContent {
        let workout = StructuredWorkout(
            name: "Tempo", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1200), target: .heartRateZone(3))])]
        )
        let summary = MicroCycleViewModel.PlannedCardSummary.make(
            plan: PlannedActivity(workoutID: workout.id, date: start, expectedLoadOverride: 70),
            workout: workout, athlete: .fixture(), calculator: StatisticsCalculator(estimator: TRIMPPlanEstimator())
        )
        return .init(summary: summary, intensity: nil, isMissed: isMissed, watchStatus: watch)
    }

    @Test("a done workout is on a filled card with its time of day, in the athlete's time zone")
    func doneCard() {
        let card = done(content())
        #expect(card.kind == .done)
        #expect(card.cardKind == .filled)
        #expect(card.timeOfDay == "22:13")
        #expect(card.figures.load == "42")
        #expect(card.plannedFigures == nil)
        #expect(done(content(), in: TimeZone(secondsFromGMT: 3600)!).timeOfDay == "23:13")
    }

    @Test("a done workout linked to a plan has the planned values under its own, and says them")
    func linked() {
        let planned = MicroCycleViewModel.LinkedPlanExpectation(
            load: 60, duration: 3600, distanceMeters: nil,
            isLoadEstimated: true, isDurationEstimated: false, isDistanceEstimated: false
        )
        let card = done(content(title: "Tempo", planned: planned))
        #expect(card.plannedFigures?.load == "60")
        #expect(card.accessibilityLabel.hasPrefix("Tempo, 22:13, "))
        #expect(card.accessibilityLabel.contains("Load 42, planned estimated 60. Planned duration 1 hour"))
        // A plan's name as the title leaves the sport to be said.
        #expect(card.accessibilityValue == Sport.running.displayName)
    }

    @Test("a done workout titled by its sport doesn't say the sport twice; an overlap and an estimate are said")
    func spokenDone() {
        let card = done(content(estimated: true, overlap: .merge))
        #expect(card.accessibilityValue == "")
        #expect(card.overlapWarning == .merge)
        #expect(card.accessibilityLabel.contains("Overlaps another activity with different data, 22:13"))
        #expect(card.accessibilityLabel.hasSuffix("Load estimated 42"))
    }

    @Test("a planned workout has no time of day, its load and no second row; VoiceOver says it is planned")
    func plannedCard() {
        let card = WorkoutCardModel.planned(plannedContent())
        #expect(card.kind == .planned)
        #expect(card.cardKind == .planned)
        #expect(card.title == "Tempo")
        #expect(card.timeOfDay == nil)
        #expect(card.figures.load == "70")
        #expect(card.plannedFigures == nil)
        #expect(card.accessibilityLabel.hasPrefix("Planned: Tempo, \(Sport.running.displayName), load 70, "))
        #expect(card.accessibilityLabel.hasSuffix("not yet done"))
        #expect(card.accessibilityHint == "Shows the workout's details")
    }

    @Test("a missed workout has no load, and is said to be missed")
    func missedCard() {
        let card = WorkoutCardModel.planned(plannedContent(isMissed: true))
        #expect(card.kind == .missed)
        #expect(card.cardKind == .missed)
        #expect(card.timeOfDay == nil)
        #expect(card.figures.load == nil)
        #expect(card.accessibilityLabel.hasPrefix("Missed: Tempo, \(Sport.running.displayName), "))
        #expect(card.accessibilityLabel.hasSuffix("not done"))
        #expect(!card.accessibilityLabel.contains("load"))
    }

    private func summary(name: String, venue: Venue? = nil) -> MicroCycleViewModel.PlannedCardContent {
        let workout = StructuredWorkout(
            name: name, sport: .running, venue: venue,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1200), target: .heartRateZone(2))])]
        )
        let summary = MicroCycleViewModel.PlannedCardSummary.make(
            plan: PlannedActivity(workoutID: workout.id, date: start), workout: workout, athlete: .fixture(),
            calculator: StatisticsCalculator(estimator: TRIMPPlanEstimator())
        )
        return .init(summary: summary, intensity: nil, isMissed: false, watchStatus: nil)
    }

    @Test("a plan named after its sport doesn't say it twice")
    func spokenSport() {
        let card = WorkoutCardModel.planned(summary(name: Sport.running.displayName))
        let sport = Sport.running.displayName
        #expect(!card.accessibilityLabel.hasPrefix("Planned: \(sport), \(sport)"))
    }

    @Test("a plan whose workout is gone has a stand-in name, no figures and no sport said")
    func workoutGone() {
        let summary = MicroCycleViewModel.PlannedCardSummary.make(
            plan: PlannedActivity(workoutID: UUID(), date: start), workout: nil, athlete: .fixture(),
            calculator: StatisticsCalculator(estimator: TRIMPPlanEstimator())
        )
        let card = WorkoutCardModel.planned(.init(summary: summary, intensity: nil, isMissed: false, watchStatus: nil))
        #expect(card.title == "Planned workout")
        #expect(card.figures.isEmpty)
        #expect(card.accessibilityLabel == "Planned: Planned workout, not yet done")
    }

    @Test("a done workout opens its details; without a load or a plan none is said")
    func bareDone() {
        let card = done(content(load: nil))
        #expect(card.figures.load == nil)
        #expect(!card.accessibilityLabel.contains("Load"))
        #expect(!card.accessibilityLabel.contains("Planned"))
        #expect(card.accessibilityHint == "Shows the activity's details")
    }

    @Test("a plan on the Watch has the mark; one that can't go there says why")
    func watch() {
        let onWatch = WorkoutCardModel.planned(plannedContent(watch: .onWatch))
        #expect(onWatch.isOnWatch)
        #expect(onWatch.watchProblem == nil)
        #expect(onWatch.accessibilityLabel.hasSuffix("on Apple Watch"))
        let unsupported = WorkoutCardModel.planned(plannedContent(watch: .unsupported(reason: "No alert.")))
        #expect(!unsupported.isOnWatch)
        #expect(unsupported.watchProblem == "No alert.")
        #expect(unsupported.accessibilityLabel.hasSuffix("can't go on Apple Watch: No alert."))
    }
}
