import Foundation
import TrainingCore

/// A run's intensity over its time (IOS-106, `docs/design/ios-redesign.md`): the bars along the bottom of its workout
/// card. A planned run's come from its steps, a done one's from its heart rate.
struct IntensityProfile: Equatable, Sendable {
    /// A stretch of one level. ``start`` and ``width`` are parts of the whole run's time.
    struct Bar: Equatable, Sendable {
        let start: Double
        let width: Double
        let level: WorkoutIntensityLevel
    }

    /// In time order, without overlap. Time without heart rate leaves a gap; neighbours of one level are one bar.
    let bars: [Bar]

    /// How many equal stretches a done run's time is cut into, each at the level of its average heart rate: about as
    /// narrow as a bar can be on a card and still be seen.
    static let activityBinCount = 60

    /// The part of the bars' time at `level`.
    func share(of level: WorkoutIntensityLevel) -> Double {
        let total = bars.reduce(0) { $0 + $1.width }
        guard total > 0 else { return 0 }
        return bars.filter { $0.level == level }.reduce(0) { $0 + $1.width } / total
    }

    /// The spread in words, for VoiceOver, e.g. "Intensity profile: 70% low, 30% high". A level whose share rounds to
    /// nothing is left out.
    ///
    /// - Parameter locale: How the percentages are written.
    func spokenSpread(locale: Locale = .current) -> String {
        let parts = WorkoutIntensityLevel.allCases.compactMap { level -> String? in
            let share = share(of: level)
            guard (share * 100).rounded() >= 1 else { return nil }
            let percent = share.formatted(.percent.precision(.fractionLength(0)).locale(locale))
            return "\(percent) \(level.spokenName)"
        }
        return "Intensity profile: " + parts.joined(separator: ", ")
    }

    /// The profile of a planned run: each step as long as it is expected to take at the athlete's pace model, at the
    /// level `PlannedIntensityClassifier` puts it in. Unlike for the card's badge, a warm-up or cool-down with a hard
    /// target shows as hard. `nil` for another sport, or a workout without any time.
    ///
    /// The card's expected duration can be forecast from the athlete's pace history, which TrainingKit doesn't give
    /// step by step: the width of a distance or open step can differ from its share of that duration.
    static func planned(_ workout: StructuredWorkout, athlete: AthleteProfile) -> IntensityProfile? {
        plannedSteps(workout, athlete: athlete).flatMap(planned(from:))
    }

    /// The profile of a planned run from its steps as ``plannedSteps(_:athlete:)`` gives them; `nil` when they take no
    /// time. For a caller that has the steps already, so they are timed and levelled once (IOS-167).
    static func planned(from steps: [PlannedStep]) -> IntensityProfile? {
        let stretches = steps.filter { $0.seconds > 0 }
        let total = stretches.reduce(0) { $0 + $1.seconds }
        guard total > 0 else { return nil }
        var elapsed: TimeInterval = 0
        return merging(stretches.map { stretch in
            defer { elapsed += stretch.seconds }
            return Bar(start: elapsed / total, width: stretch.seconds / total, level: stretch.level)
        })
    }

    /// One step of a planned run as the profile times it: how long it is expected to take and its level.
    struct PlannedStep: Equatable, Sendable {
        let seconds: TimeInterval
        let level: WorkoutIntensityLevel
    }

    /// The steps of a planned run in the order they are run, repetitions unfolded (a block repeated 0 times has none),
    /// each as ``planned(_:athlete:)`` times and levels it, so a step's place on the profile can be found (IOS-167).
    /// A step expected to take no time is kept, with 0 seconds. `nil` for another sport.
    static func plannedSteps(_ workout: StructuredWorkout, athlete: AthleteProfile) -> [PlannedStep]? {
        guard workout.sport == .running else { return nil }
        let estimator = WorkoutDurationEstimator()
        var result: [PlannedStep] = []
        for block in workout.blocks {
            let steps = block.steps.map { step in
                PlannedStep(seconds: estimator.duration(for: step, athlete: athlete), level: level(of: step, athlete: athlete))
            }
            for _ in 0..<max(block.repetitions, 0) {
                result += steps
            }
        }
        return result
    }

    /// The profile of a done run, from its heart rate and the zones in force when it started: zones 1 and 2 (and below)
    /// low, 3 moderate, 4 and 5 high. `nil` for another sport, without zone settings that give those limits, or without
    /// heart rate.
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
        guard let aerobic = zones.zoneRatioRange(2), let tempo = zones.zoneRatioRange(3) else { return nil }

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
            let ratio = zones.deltaHRRatio(for: beats[bin] / seconds[bin])
            let level: WorkoutIntensityLevel = ratio >= tempo.upperBound ? .high : ratio >= aerobic.upperBound ? .moderate : .low
            return Bar(start: Double(bin) * width, width: width, level: level)
        }
        return bars.isEmpty ? nil : merging(bars)
    }

    /// A step's level, asked of TrainingKit's classifier as a workout of that step alone, so that targets are read
    /// as for the card's badge. The classifier caps a warm-up and a cool-down at zone 2; one with a target it can
    /// read is asked about as work, to get the target's own level.
    private static func level(of step: WorkoutStep, athlete: AthleteProfile) -> WorkoutIntensityLevel {
        var probe = step
        probe.goal = .time(1)
        switch step.target {
        case .heartRateZone, .heartRateZoneRange, .pace, .rpe:
            probe.kind = .work
        // In bpm, so only read with zone limits: settings alone can lack them (lactate threshold without its rate).
        case .heartRateRange:
            if hasZoneLimits(athlete) { probe.kind = .work }
        // Nothing it can read: the classifier's default for the step's role.
        case .power, .phaseIntensity, nil:
            break
        }
        let workout = StructuredWorkout(name: "", sport: .running, blocks: [WorkoutBlock(steps: [probe])])
        let assessment = PlannedIntensityClassifier().assess(workout, athlete: athlete)
        if assessment.hardSeconds > 0 { return .high }
        return assessment.moderateSeconds > 0 ? .moderate : .low
    }

    /// Whether the athlete's current settings give every zone's limits.
    private static func hasZoneLimits(_ athlete: AthleteProfile) -> Bool {
        guard let settings = athlete.currentHeartRateZoneSettings else { return false }
        let zones = HeartRateZoneModel(settings: settings)
        return (1...5).allSatisfy { zones.zoneRatioRange($0) != nil }
    }

    /// `bars` with touching neighbours of one level joined.
    private static func merging(_ bars: [Bar]) -> IntensityProfile {
        var merged: [Bar] = []
        for bar in bars {
            if let previous = merged.last, previous.level == bar.level,
               abs(previous.start + previous.width - bar.start) < 1e-9 {
                merged[merged.count - 1] = Bar(
                    start: previous.start, width: bar.start + bar.width - previous.start, level: bar.level
                )
            } else {
                merged.append(bar)
            }
        }
        return IntensityProfile(bars: merged)
    }
}
