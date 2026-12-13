import Foundation
import TrainingCore

/// A run's intensity over its time (IOS-106, `docs/design/ios-redesign.md`): the bars along the bottom of its workout
/// card. A planned run's come from its steps, a done one's from its heart rate. Each bar is in one of the five heart-rate
/// zones, drawn in the zone's colour as everywhere else in the app (IOS-173).
struct IntensityProfile: Equatable, Sendable {
    /// A stretch in one zone. ``start`` and ``width`` are parts of the whole run's time.
    struct Bar: Equatable, Sendable {
        let start: Double
        let width: Double
        let zone: HeartRateZone
    }

    /// In time order, without overlap. Time without heart rate leaves a gap; neighbours in one zone are one bar.
    let bars: [Bar]

    /// How many equal stretches a done run's time is cut into, each in the zone of its average heart rate: about as
    /// narrow as a bar can be on a card and still be seen.
    static let activityBinCount = 60

    /// The part of the bars' time in `zone`.
    func share(of zone: HeartRateZone) -> Double {
        let total = bars.reduce(0) { $0 + $1.width }
        guard total > 0 else { return 0 }
        return bars.filter { $0.zone == zone }.reduce(0) { $0 + $1.width } / total
    }

    /// The spread in words, for VoiceOver, e.g. "Intensity profile: 70% zone 1, 30% zone 4". A zone whose share rounds
    /// to nothing is left out.
    ///
    /// - Parameter locale: How the percentages are written.
    func spokenSpread(locale: Locale = .current) -> String {
        let parts = HeartRateZone.allCases.compactMap { zone -> String? in
            let share = share(of: zone)
            guard (share * 100).rounded() >= 1 else { return nil }
            let percent = share.formatted(.percent.precision(.fractionLength(0)).locale(locale))
            return "\(percent) \(zone.spokenName)"
        }
        return "Intensity profile: " + parts.joined(separator: ", ")
    }

    /// The profile of a planned run: each step as long as it is expected to take at the athlete's pace model, in the
    /// zone `PlannedIntensityClassifier` reads its target as (a heart-rate zone or range, a pace, an RPE). Unlike for the
    /// card's badge, a warm-up or cool-down with a hard target shows as hard. `nil` for another sport, or a workout
    /// without any time.
    ///
    /// The card's expected duration can be forecast from the athlete's pace history, which TrainingKit doesn't give
    /// step by step: the width of a distance or open step can differ from its share of that duration.
    static func planned(_ workout: StructuredWorkout, athlete: AthleteProfile) -> IntensityProfile? {
        plannedSteps(workout, athlete: athlete).flatMap(planned(from:))
    }

    /// The profile of a planned run from its steps as ``plannedSteps(_:athlete:)`` gives them; `nil` when they take no
    /// time. For a caller that has the steps already, so they are timed and put in a zone once (IOS-167).
    static func planned(from steps: [PlannedStep]) -> IntensityProfile? {
        let stretches = steps.filter { $0.seconds > 0 }
        let total = stretches.reduce(0) { $0 + $1.seconds }
        guard total > 0 else { return nil }
        var elapsed: TimeInterval = 0
        return merging(stretches.map { stretch in
            defer { elapsed += stretch.seconds }
            return Bar(start: elapsed / total, width: stretch.seconds / total, zone: stretch.zone)
        })
    }

    /// One step of a planned run as the profile times it: how long it is expected to take and its zone.
    struct PlannedStep: Equatable, Sendable {
        let seconds: TimeInterval
        let zone: HeartRateZone
        /// Whether the zone is the step's target's; without a target the classifier can read (none, power, phase
        /// intensity), it is the one assumed for the step's role: zone 3 for work, zone 1 for the rest.
        let hasTarget: Bool
    }

    /// The steps of a planned run in the order they are run, repetitions unfolded (a block repeated 0 times has none),
    /// each as ``planned(_:athlete:)`` times it and puts it in a zone, so a step's place on the profile can be found (IOS-167).
    /// A step expected to take no time is kept, with 0 seconds. `nil` for another sport.
    static func plannedSteps(_ workout: StructuredWorkout, athlete: AthleteProfile) -> [PlannedStep]? {
        guard workout.sport == .running else { return nil }
        return timedSteps(workout, athlete: athlete)
    }

    /// ``plannedSteps(_:athlete:)`` for a workout of any sport, for the expected time in zones (IOS-173), which a ride
    /// has too.
    static func timedSteps(_ workout: StructuredWorkout, athlete: AthleteProfile) -> [PlannedStep] {
        let estimator = WorkoutDurationEstimator()
        var result: [PlannedStep] = []
        for block in workout.blocks {
            let steps = block.steps.map { step in
                let zone = zone(of: step, athlete: athlete)
                return PlannedStep(
                    seconds: estimator.duration(for: step, athlete: athlete), zone: zone ?? defaultZone(for: step.kind),
                    hasTarget: zone != nil)
            }
            for _ in 0..<max(block.repetitions, 0) {
                result += steps
            }
        }
        return result
    }

    /// The profile of a done run, from its heart rate and the zones in force when it started, below zone 1 counted as
    /// zone 1. `nil` for another sport, without zone settings that give every zone's limits, or without heart rate.
    ///
    /// - Parameters:
    ///   - activity: The completed activity.
    ///   - athlete: Supplies the zone settings.
    ///   - gapThresholdSeconds: Samples further apart than this are a pause, as in the app's time in zone.
    static func performed(
        _ activity: Activity, athlete: AthleteProfile,
        gapThresholdSeconds: TimeInterval = StatisticsCalculator().gapThresholdSeconds
    ) -> IntensityProfile? {
        guard activity.sport == .running, let settings = athlete.heartRateZoneSettings(asOf: activity.start) else {
            return nil
        }
        let zones = HeartRateZoneModel(settings: settings)
        // `zone(forBPM:)` is nil for any heart rate when the settings can't give every zone's limits (lactate threshold
        // without its rate): no profile then, rather than one in a single zone.
        guard zones.zone(forBPM: 0) != nil else { return nil }

        let samples = activity.heartRate.sorted { $0.time < $1.time }
        // The pairs of samples that count: those closer together than a pause.
        let pairs = zip(samples, samples.dropFirst()).filter { previous, current in
            let gap = current.time.timeIntervalSince(previous.time)
            return gap > 0 && gap <= gapThresholdSeconds
        }
        guard let last = pairs.last?.1 else { return nil }
        // Heart rate can run on past the duration, which leaves pauses out. A stray sample long after the run, which
        // is in no pair, doesn't count.
        let span = max(activity.duration, last.time.timeIntervalSince(activity.start))
        guard span > 0 else { return nil }
        let binLength = span / Double(activityBinCount)
        var seconds = [TimeInterval](repeating: 0, count: activityBinCount)
        var beats = [Double](repeating: 0, count: activityBinCount)
        for (previous, current) in pairs {
            let from = max(previous.time.timeIntervalSince(activity.start), 0)
            let to = min(current.time.timeIntervalSince(activity.start), span)
            guard to > from else { continue }
            let bpm = (previous.bpm + current.bpm) / 2
            let firstBin = min(Int(from / binLength), activityBinCount - 1)
            let lastBin = min(Int(to / binLength), activityBinCount - 1)
            for bin in firstBin...lastBin {
                let overlap = min(to, Double(bin + 1) * binLength) - max(from, Double(bin) * binLength)
                guard overlap > 0 else { continue }
                seconds[bin] += overlap
                beats[bin] += bpm * overlap
            }
        }
        let width = 1 / Double(activityBinCount)
        let bars = (0..<activityBinCount).compactMap { bin -> Bar? in
            guard seconds[bin] > 0 else { return nil }
            let number = zones.zone(forBPM: beats[bin] / seconds[bin]) ?? 1
            return Bar(start: Double(bin) * width, width: width, zone: HeartRateZone(rawValue: min(max(number, 1), 5)) ?? .recovery)
        }
        return bars.isEmpty ? nil : merging(bars)
    }

    /// The zone of a step's target, asked of TrainingKit's classifier as a workout of that step alone, so that targets
    /// are read as for the expected time in zones (IOS-168): a warm-up or cool-down isn't capped at zone 2, and an RPE
    /// or a pace has its own zone (IOS-173). `nil` when the classifier can't read the target: none, power, phase
    /// intensity, or a heart-rate range without zone limits.
    private static func zone(of step: WorkoutStep, athlete: AthleteProfile) -> HeartRateZone? {
        var probe = step
        probe.goal = .time(1)
        let workout = StructuredWorkout(name: "", sport: .running, blocks: [WorkoutBlock(steps: [probe])])
        let times = PlannedIntensityClassifier().plannedTimeInZones(workout, athlete: athlete)
        return (1...5).first { times.seconds(inZone: $0) > 0 }.flatMap(HeartRateZone.init(rawValue:))
    }

    /// The zone assumed for a step without a readable target, as the classifier assumes it: work is tempo, the rest easy.
    private static func defaultZone(for kind: StepKind) -> HeartRateZone {
        kind == .work ? .tempo : .recovery
    }

    /// `bars` with touching neighbours in one zone joined.
    private static func merging(_ bars: [Bar]) -> IntensityProfile {
        var merged: [Bar] = []
        for bar in bars {
            if let previous = merged.last, previous.zone == bar.zone,
               abs(previous.start + previous.width - bar.start) < 1e-9 {
                merged[merged.count - 1] = Bar(
                    start: previous.start, width: bar.start + bar.width - previous.start, zone: bar.zone
                )
            } else {
                merged.append(bar)
            }
        }
        return IntensityProfile(bars: merged)
    }
}
