import Foundation
import TrainingCore
import TrainingWatchKit

/// Drives the activity detail screen (design doc §2.2): a completed activity's stats, computed
/// once via `StatisticsCalculator` rather than re-derived by hand — sport, distance, duration,
/// average heart rate, time-in-zone breakdown, and load/TRIMP all come straight from
/// `ActivitySummary`.
///
/// Immutable after creation — there's nothing here that changes over the screen's lifetime, so
/// this is a plain struct rather than an `@Observable` class.
public struct ActivityDetailViewModel {
    public let activity: Activity
    public let summary: ActivitySummary

    /// Whether the load is an estimate rather than measured (MVP2-8).
    public var isLoadEstimated: Bool {
        summary.load.method.isEstimate
    }

    /// Whether the load was scored from perceived effort rather than heart rate — the sheet says so
    /// under the load (MVP2-8).
    public var isLoadFromPerceivedEffort: Bool {
        summary.load.method == .durationRPE
    }
    /// The athlete's timezone — the view formats every date with this, not the device's default.
    public let timeZone: TimeZone
    /// Whether it was dark when the activity started, by the sun where it took place: the weather's moon, and the automatic map
    /// type's dark map (IOS-149). Worked out once: the activity and the time zone don't change while the screen is open, and the
    /// views ask on every render.
    let startedAtNight: Bool
    /// This activity's overlap issue, if any (MVP1-63) — see `MicroCycleViewModel.overlapContext(for:)`.
    /// The detail screen shows an "Overlap" section with resolution actions when non-`nil`.
    public let overlapContext: OverlapContext?
    /// This activity's link to a planned workout and what it could be linked to instead (MVP2-42);
    /// `nil` when there's nothing to show. See `MicroCycleViewModel.planLinkContext(for:)`.
    public let planLinkContext: PlanLinkContext?
    /// What the heart-rate and pace charts draw, with the recorded steps as markers (MVP2-146).
    public let chartData: ActivityChartData
    /// The grade-adjusted pace of a hilly run (IOS-133), whose range ``chartData``'s pace axis shares; `nil` for any other activity.
    let gradeAdjusted: ActivityGradeAdjusted?
    /// The distance over time, for the distances under the charts' time axis; empty without speed samples (IOS-124).
    let distanceTrack: ActivityDistanceTrack
    /// Splits, histograms and distance ticks, worked out on first use and kept (see ``ActivityPaceCache``).
    private let paceCache = ActivityPaceCache()
    /// The sheet's title: the linked plan's workout name, else the sport's name (MVP2-152); see
    /// ``MicroCycleViewModel/activityTitle(for:)``.
    public let title: String
    /// What the activity is called without a name of its own, as the Edit screen's empty title field shows it
    /// (IOS-119); see ``MicroCycleViewModel/defaultActivityTitle(for:)``.
    public let defaultTitle: String
    /// Why this test activity's result couldn't be measured, with what to do about it, or `nil` when
    /// it isn't a test or was measured (MVP2-157). See ``MicroCycleViewModel/checkForFieldTestResult()``.
    public let fieldTestFailureMessage: String?
    /// The activity's intensity as its card shows it (MVP2-43), whose colour the header of an activity without a route
    /// takes (IOS-118); `nil` when there is nothing to classify it from.
    public let intensity: IntensityAssessment?
    /// The highest heart rate held for ``sustainedWindow`` (IOS-118), for the details grid: worked out once here, since
    /// it reads every sample.
    public let sustainedMaximumHeartRate: Double?
    /// The heart rate card's line, in the zones that applied when the activity started (IOS-123); `nil` without
    /// enough heart rate to draw.
    public let heartRate: ActivityHeartRate?
    /// The elevation card's line and figures (IOS-130); `nil` without elevation samples, as for indoor activities.
    let elevation: ActivityElevation?
    /// The running dynamics card's metrics (IOS-132), in the card's order; empty for a sport without steps and for an
    /// activity with no cadence or running dynamics.
    let runningMetrics: [ActivityRunningMetric]
    /// The power over time with its figures and histogram (IOS-131); `nil` without power readings.
    public let power: ActivityPower?
    /// This activity's heart-rate histogram over the same zones, for the heart rate detail screen (IOS-123).
    public let heartRateHistogram: HeartRateHistogram
    /// The same zones as the Watch's zone dial counts in them; `nil` when they can't be worked out.
    let zoneBands: ZoneBands?
    /// The tags under the title (IOS-120): the athlete's choice, or else the linked plan's; see
    /// `TrainingModel.tags(for:)`.
    public let tags: [ActivityTag]
    /// The athlete's pairs of shoes (IOS-145), to name this activity's and to offer on the Edit screen.
    public let shoes: [Shoe]
    private let athlete: AthleteProfile
    private let planWorkout: StructuredWorkout?

    /// Creates a detail view model for `activity`.
    ///
    /// - Parameters:
    ///   - activity: The completed activity to summarize.
    ///   - athlete: Supplies the heart-rate zone settings effective on `activity.start`.
    ///   - overlapContext: This activity's overlap issue, if any (MVP1-63).
    ///   - planLinkContext: This activity's plan link and its alternatives, if any (MVP2-42).
    ///   - planWorkout: The workout of the plan this activity completed, to say what each recorded
    ///     step was on the charts (MVP2-146).
    ///   - title: The sheet's title; the sport's name when `nil`.
    ///   - defaultTitle: The title without the athlete's own name for it; the sport's name when `nil`.
    ///   - fieldTestFailureMessage: Why a field test's result couldn't be measured, if it couldn't.
    ///   - intensity: The activity's intensity, for the header's colour.
    ///   - tags: The tags to show; the athlete's own choice when `nil`.
    ///   - calculator: Computes the summary; defaults to `StatisticsCalculator()`'s standard
    ///     calculators (the same ones `TrainingModel` uses for the fitness series), so the load
    ///     shown here always agrees with what fed the week view's chart.
    public init(
        activity: Activity,
        athlete: AthleteProfile,
        overlapContext: OverlapContext? = nil,
        planLinkContext: PlanLinkContext? = nil,
        planWorkout: StructuredWorkout? = nil,
        title: String? = nil,
        defaultTitle: String? = nil,
        fieldTestFailureMessage: String? = nil,
        intensity: IntensityAssessment? = nil,
        tags: [ActivityTag]? = nil,
        shoes: [Shoe] = [],
        calculator: StatisticsCalculator = StatisticsCalculator()
    ) {
        self.activity = activity
        self.summary = calculator.summary(for: activity, athlete: athlete)
        self.timeZone = athlete.timeZone
        self.startedAtNight = Daylight.isNight(at: activity.start, bounds: activity.geographicBounds, timeZone: athlete.timeZone)
        self.overlapContext = overlapContext
        self.planLinkContext = planLinkContext
        self.title = title ?? activity.sport.displayName
        self.defaultTitle = defaultTitle ?? activity.sport.displayName
        self.fieldTestFailureMessage = fieldTestFailureMessage
        self.intensity = intensity
        self.sustainedMaximumHeartRate = Self.sustainedMaximum(of: activity.heartRate)
        let paceData = ActivityChartData.make(for: activity, workout: planWorkout)
        // The athlete's own grade-cost curve in effect on the run's day (IOS-189), the standard one until a fit has been
        // confirmed; the splits take their grade-adjusted pace from this too.
        let gradeAdjusted = ActivityGradeAdjusted.make(
            activity: activity, chartData: paceData, model: athlete.gradeCostModel(asOf: activity.start))
        // A hilly run's pace and grade-adjusted pace charts share one range holding both (IOS-133).
        self.chartData = gradeAdjusted.map { paceData.withPaceDomain($0.domain) } ?? paceData
        self.gradeAdjusted = gradeAdjusted
        self.distanceTrack = ActivityDistanceTrack(speed: activity.speed, start: activity.start)
        self.elevation = ActivityElevation.make(
            activity: activity, duration: chartData.duration, track: distanceTrack)
        self.runningMetrics = ActivityRunningMetric.make(activity: activity, duration: chartData.duration, elevation: elevation,
            heightCentimeters: athlete.heightCentimeters)
        self.power = ActivityPower.make(activity: activity, duration: chartData.duration, athlete: athlete)
        self.heartRate = ActivityHeartRate.make(
            activity: activity, athlete: athlete, chartData: chartData,
            averageBPM: summary.averageHeartRateBPM, maximumBPM: sustainedMaximumHeartRate)
        self.heartRateHistogram = HeartRateHistogram.aggregating(
            [activity], athlete: athlete, asOf: activity.start, statisticsCalculator: calculator)
        self.zoneBands = athlete.heartRateZoneSettings(asOf: activity.start)
            .flatMap { ZoneBands(zones: WatchZones(settings: $0)) }
        self.tags = tags ?? activity.tags ?? []
        self.shoes = shoes
        self.athlete = athlete
        self.planWorkout = planWorkout
    }

    /// The name of the pair it was done in, or `nil` for none or a pair that is gone.
    public var shoeName: String? {
        shoes.first { $0.id == activity.shoeID }?.displayName
    }

    /// The planned workout against what was done, for the planned workout card and its detail screen (IOS-126); `nil`
    /// without a linked workout. Scoring reads every sample, so it is worked out on first use and kept (see
    /// ``ActivityPaceCache``), not each time the screen builds this view model.
    public var planComparison: ActivityPlanComparison? {
        paceCache.comparison {
            ActivityPlanComparison.make(
                activity: activity, workout: planWorkout, athlete: athlete,
                blocks: planLinkContext?.linkedPlanSteps ?? [], areRecorded: planLinkContext?.linkedPlanStepsAreRecorded ?? false,
                afterPlan: planLinkContext?.linkedPlanAfter)
        }
    }
}

// MARK: - Pace and distance, worked out once (IOS-124)

extension ActivityDetailViewModel {
    /// The splits for `measure`, from the speed samples; worked out on the first call and kept, so a view can ask in
    /// its body without integrating the samples again.
    func paceSplits(measure: ActivityPaceMeasure) -> [ActivitySplit] {
        paceCache.splits(for: measure) { ActivitySplit.make(track: distanceTrack, measure: measure) }
    }

    /// The splits for `measure` with their average heart rate and grade-adjusted pace, for the splits table; worked out on
    /// the first call and kept.
    func splitRows(measure: ActivityPaceMeasure) -> [ActivitySplitRow] {
        // The splits and the grade-adjusted pace first, outside the cache's lock: the cache's lock is not reentrant, so
        // asking it for them from inside the rows' closure would wait for itself.
        let splits = paceSplits(measure: measure)
        let gradeAdjusted = gradeAdjusted
        return paceCache.rows(for: measure) {
            ActivitySplitRow.make(
                splits: splits, track: distanceTrack, heartRate: activity.heartRate, start: activity.start,
                gradeAdjusted: gradeAdjusted.map { ($0.pace, measure) })
        }
    }


    /// The rows of the best efforts graph (IOS-140) with `sport` shown: only a run has best efforts. They are the stored
    /// ones; where none are stored (an older run before the backfill reached it, or the sport just changed to running)
    /// they are worked out here as the store would, and kept.
    func bestEffortRows(sport: Sport, measure: ActivityPaceMeasure) -> [ActivityBestEffortRow] {
        guard sport == .running else { return [] }
        let efforts = activity.bestEfforts ?? paceCache.bestEfforts {
            var run = activity
            run.sport = .running
            return BestEffortCalculator().bestEfforts(of: run)
        }
        return ActivityBestEffortRow.make(efforts: efforts, measure: measure, end: chartData.duration)
    }

    /// The pace histogram for `measure`; worked out on the first call and kept.
    func paceHistogram(measure: ActivityPaceMeasure) -> ActivityPaceHistogram? {
        paceCache.histogram(for: measure) { ActivityPaceHistogram.make(chartData: chartData, measure: measure) }
    }

    /// The distances the charts' time axis writes under its times: 0 at the start, then the round distances
    /// (``ActivityDistanceTrack/ticks(in:maximumCount:)``); empty without speed samples. Kept after the first call.
    func distanceTicks(in system: DistanceSystem) -> [(elapsed: Double, meters: Double)] {
        paceCache.ticks(for: system) {
            distanceTrack.isEmpty ? [] : [(elapsed: 0, meters: 0)] + distanceTrack.ticks(in: system)
        }
    }

    /// What VoiceOver adds to a chart's value for the distance row: the activity's distance; empty without speed samples.
    func spokenDistance(in system: DistanceSystem = .deviceDefault) -> String {
        distanceTrack.isEmpty ? "" : ", \(ActivityDistanceTrack.axisText(meters: distanceTrack.totalMeters, in: system)) in total"
    }
}
