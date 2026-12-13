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

    private func activity(venue: Venue? = nil, climb: Double? = nil) -> Activity {
        Activity(
            source: .manual, sport: .running, venue: venue, start: start, duration: 3000, distanceMeters: 9000,
            elevation: climb.map { ElevationStats(gainMeters: $0, lossMeters: 0, minMeters: 0, maxMeters: $0) }
        )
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
        isMissed: Bool = false, watch: MicroCycleViewModel.PlannedWatchStatus? = nil,
        intensity: IntensityAssessment? = nil
    ) -> MicroCycleViewModel.PlannedCardContent {
        let workout = StructuredWorkout(
            name: "Tempo", sport: .running,
            blocks: [WorkoutBlock(steps: [WorkoutStep(kind: .work, goal: .time(1200), target: .heartRateZone(3))])]
        )
        let summary = MicroCycleViewModel.PlannedCardSummary.make(
            plan: PlannedActivity(workoutID: workout.id, date: start, expectedLoadOverride: 70),
            workout: workout, athlete: .fixture(), calculator: StatisticsCalculator(estimator: TRIMPPlanEstimator())
        )
        return .init(summary: summary, intensity: intensity, isMissed: isMissed, watchStatus: watch)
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

    @Test("a plan named after its sport doesn't say it twice, unless the venue adds to it")
    func spokenSport() {
        let sport = Sport.running.displayName
        let plain = WorkoutCardModel.planned(summary(name: sport))
        #expect(plain.accessibilityLabel.hasPrefix("Planned: \(sport), "))
        #expect(!plain.accessibilityLabel.hasPrefix("Planned: \(sport), \(sport)"))
        let venue = Venue.indoor(.treadmill)
        let indoor = WorkoutCardModel.planned(summary(name: sport, venue: venue))
        #expect(indoor.accessibilityLabel.hasPrefix("Planned: \(sport), \(Sport.running.displayName(venue: venue)), "))
    }

    @Test("a done workout titled by its sport still says a venue")
    func spokenVenue() {
        let venue = Venue.indoor(.treadmill)
        let card = WorkoutCardModel.done(activity(venue: venue), content: content(), timeZone: utc, locale: locale)
        #expect(card.accessibilityValue == Sport.running.displayName(venue: venue))
    }

    @Test("a done workout says its climb, a load that couldn't be scored and the planned distance")
    func spokenExtent() {
        let planned = MicroCycleViewModel.LinkedPlanExpectation(
            load: 60, duration: nil, distanceMeters: 10_000,
            isLoadEstimated: false, isDurationEstimated: false, isDistanceEstimated: true
        )
        let card = WorkoutCardModel.done(
            activity(climb: 240), content: content(load: nil, planned: planned), timeZone: utc, locale: locale
        )
        #expect(card.accessibilityLabel.contains("climb " + WorkoutCardStyle.spokenAscent(meters: 240)))
        #expect(card.accessibilityLabel.contains("Load not scored, planned 60"))
        let distance = WorkoutCardStyle.spokenDistance(meters: 10_000)
        #expect(card.accessibilityLabel.hasSuffix(". Planned distance estimated \(distance)"))
    }

    @Test("a planned workout's intensity is said, a missed one's isn't")
    func spokenIntensity() {
        let hard = IntensityAssessment(
            category: .high, source: .planned, confidence: .high, hardSeconds: 0, moderateSeconds: 0
        )
        let planned = WorkoutCardModel.planned(plannedContent(intensity: hard))
        #expect(planned.intensity == hard)
        #expect(planned.accessibilityLabel.contains("high intensity"))
        let missed = WorkoutCardModel.planned(plannedContent(isMissed: true, intensity: hard))
        #expect(!missed.accessibilityLabel.contains("intensity"))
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
        #expect(!card.hasFiguresRow)
        #expect(!card.hasContentUnderName)
        #expect(card.accessibilityLabel == "Planned: Planned workout, not yet done")
    }

    @Test("the Watch mark alone makes a row under the name; a Watch problem stands there without one")
    func underName() {
        let summary = MicroCycleViewModel.PlannedCardSummary.make(
            plan: PlannedActivity(workoutID: UUID(), date: start), workout: nil, athlete: .fixture(),
            calculator: StatisticsCalculator(estimator: TRIMPPlanEstimator())
        )
        let onWatch = WorkoutCardModel.planned(
            .init(summary: summary, intensity: nil, isMissed: false, watchStatus: .onWatch)
        )
        #expect(onWatch.hasFiguresRow && onWatch.hasContentUnderName)
        let problem = WorkoutCardModel.planned(
            .init(summary: summary, intensity: nil, isMissed: false, watchStatus: .unsupported(reason: "No alert."))
        )
        #expect(!problem.hasFiguresRow && problem.hasContentUnderName)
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

    @Test("a run's profile goes on its card and its spread to VoiceOver")
    func profile() {
        let profile = IntensityProfile(bars: [.init(start: 0, width: 1, zone: .recovery)])
        var doneContent = content()
        doneContent.profile = profile
        let doneCard = done(doneContent)
        #expect(doneCard.profile == profile)
        #expect(doneCard.accessibilityValue == "Intensity profile: 100% zone 1")
        var plannedRun = plannedContent()
        plannedRun.profile = profile
        let plannedCard = WorkoutCardModel.planned(plannedRun, locale: locale)
        #expect(plannedCard.profile == profile)
        #expect(plannedCard.accessibilityValue == "Intensity profile: 100% zone 1")
        #expect(done(content()).profile == nil)
    }
}
