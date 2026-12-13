import Foundation
import TrainingCore

/// One metric of the running dynamics card (IOS-132): cadence, ground contact time, vertical oscillation, step length
/// or the vertical ratio over time, with the median and the range most of the run lay in.
///
/// The rules are the athlete's (`docs/design/activity-sheet.md`, "Running dynamics"):
/// - Moments of walking, stops and very slow running are left out of the figures (the line still shows them).
/// - Readings count for how long they lasted, not one each.
/// - The headline is the median with the 10th to 90th percentile beside it. There is no maximum: it is a sensor
///   spike, a sprint or a descent.
public struct ActivityRunningMetric: Equatable, Sendable, Identifiable {
    /// Which metric a line is. The cases are in the order the card shows them.
    public enum Kind: CaseIterable, Sendable {
        /// Steps a minute: steps, not strides (170–190 is usual).
        case cadence
        /// Revolutions a minute of a ride's pedals (IOS-152): the cycling cadence card.
        case pedalCadence
        /// Milliseconds a foot stays on the ground.
        case groundContactTime
        /// Centimetres the torso moves up and down.
        case verticalOscillation
        /// Metres between one step and the next: a step, not a stride, to match the cadence.
        case stepLength
        /// The vertical oscillation as a share of the step length, in percent (derived).
        case verticalRatio

        /// The card's title for the metric.
        public var title: String {
            switch self {
            case .cadence, .pedalCadence: "Cadence"
            case .groundContactTime: "Ground Contact Time"
            case .verticalOscillation: "Vertical Oscillation"
            case .stepLength: "Step Length"
            case .verticalRatio: "Vertical Ratio"
            }
        }

        /// The least height of the axis, in the metric's own unit, so a steady value doesn't look jumpy.
        fileprivate var minimumSpan: Double {
            switch self {
            case .cadence, .pedalCadence: 30
            case .groundContactTime: 60
            case .verticalOscillation: 4
            case .stepLength: 0.3
            case .verticalRatio: 4
            }
        }

        /// What the axis' ends are rounded outwards to.
        fileprivate var rounding: Double {
            switch self {
            case .cadence, .pedalCadence, .groundContactTime: 10
            case .verticalOscillation, .verticalRatio: 1
            case .stepLength: 0.1
            }
        }
    }

    /// One reading of the line.
    public struct Point: Equatable, Sendable {
        /// Seconds since the activity began.
        public let elapsed: TimeInterval
        /// The value in the metric's own unit: steps a minute, milliseconds, centimetres, metres or percent.
        public let value: Double
        /// Which unbroken stretch the point belongs to: a pause starts a new one.
        public let segment: Int
    }

    public let kind: Kind
    public var id: Kind { kind }
    /// The readings in order, averaged down to at most ``ActivityChartData/maximumPoints``.
    public let points: [Point]
    /// The charts' time axis runs from 0 to this.
    public let duration: TimeInterval
    /// The value half of the running lay under.
    public let median: Double
    /// The 10th percentile: a tenth of the running lay under this.
    public let low: Double
    /// The 90th percentile: a tenth of the running lay over this.
    public let high: Double
    /// The axis, worked out once: the chart reads it twice on every render.
    let yDomain: ClosedRange<Double>
    /// The running moments that have a speed, for ``paceBands(in:)``.
    let moments: [Moment]
    /// For cadence: whether the speed fits the cadence and the step length (IOS-152); `nil` for the other metrics or
    /// without the readings to say.
    var speedCheck: SpeedCheck? = nil
    /// For step length: the athlete's height in centimetres, when known, for ``shareOfHeight`` (IOS-154).
    var heightCentimeters: Double? = nil
    /// The medians by pace band and grade zone, worked out once in ``make(activity:duration:elevation:)``: the tables read
    /// them on every render and the moments they come from are thousands.
    private(set) var bands = Bands()

    /// One running reading with the speed at its moment and how long it lasted.
    struct Moment: Equatable, Sendable {
        let value: Double
        let weight: Double
        /// Metres a second.
        let speed: Double
        /// The grade at the moment, as a fraction, when the route's altitude says.
        let grade: Double?
    }

    // MARK: Which moments count

    /// The speed, in metres a second, from which a run counts as running: slower is walking or a stop.
    static let minimumRunningSpeed = 1.5
    /// The cadence from which a moment counts as running where there is no speed to go by.
    static let minimumRunningCadence = 130.0
    /// The speed below which a moment has no pace band: a pace of over 20 minutes a kilometre is a crawl.
    static let minimumPaceSpeed = 1000.0 / 1200.0
    /// How far a speed or cadence reading may lie from a moment and still say what it was.
    static let reach: TimeInterval = 15

    /// The sports whose cadence is steps a minute; a ride's is revolutions and gets no running dynamics card.
    static func isStepCadence(_ sport: Sport) -> Bool {
        switch sport {
        case .running, .walking, .hiking: true
        default: false
        }
    }

    /// The sports whose cadence is the pedals' revolutions a minute (IOS-152).
    static func isPedalCadence(_ sport: Sport) -> Bool { sport == .cycling }

    /// A reading of one metric, before it is aggregated.
    fileprivate struct Reading {
        let time: Date
        let value: Double
    }

    /// Whether a moment counts towards the figures: a running cadence counts it, else the speed decides, and without
    /// either it counts.
    fileprivate struct Gate {
        let speeds: [Reading]
        let cadences: [Reading]
        let minimumSpeed: Double
        let minimumCadence: Double

        init(activity: Activity) {
            speeds = activity.speed.map { Reading(time: $0.time, value: $0.metersPerSecond) }.sorted { $0.time < $1.time }
            cadences = (activity.cadenceSamples ?? []).map { Reading(time: $0.time, value: $0.perMinute) }
                .sorted { $0.time < $1.time }
            // Only a run is judged by its pace: a walk or a hike is all walking.
            let isRun = activity.sport == .running
            minimumSpeed = isRun ? ActivityRunningMetric.minimumRunningSpeed : ActivityChartData.minimumMovingSpeed
            minimumCadence = isRun ? ActivityRunningMetric.minimumRunningCadence : 0
        }

        func isRunning(at time: Date) -> Bool {
            let speed = ActivityRunningMetric.nearest(in: speeds, to: time)
            let cadence = ActivityRunningMetric.nearest(in: cadences, to: time)
            // A running cadence counts whatever the speed: a very steep climb is slow but still running, and a walk's
            // cadence is well under it.
            if let cadence, cadence >= minimumCadence, minimumCadence > 0 { return true }
            if let speed { return speed >= minimumSpeed }
            return cadence.map { $0 >= minimumCadence } ?? true
        }
    }

    /// The value of the reading closest to `time` within ``reach``, or `nil`; `readings` in time order.
    fileprivate static func nearest(in readings: [Reading], to time: Date) -> Double? {
        var low = 0, high = readings.count
        while low < high {
            let middle = (low + high) / 2
            if readings[middle].time < time { low = middle + 1 } else { high = middle }
        }
        let candidates = [low - 1, low].filter { readings.indices.contains($0) }
        let best = candidates.min { abs(readings[$0].time.timeIntervalSince(time)) < abs(readings[$1].time.timeIntervalSince(time)) }
        guard let best, abs(readings[best].time.timeIntervalSince(time)) <= reach else { return nil }
        return readings[best].value
    }

    // MARK: Making the metrics

    /// The metrics `activity` has, in the card's order: those with at least two readings and some running to take
    /// the figures from. A reading of zero is left out, so a ride's cadence is the pedalling cadence: coasting doesn't
    /// pull the median down. Empty for an activity with none, as for an indoor walk.
    ///
    /// - Parameters:
    ///   - activity: The completed activity.
    ///   - duration: Where the other charts' time axis ends, so they line up.
    ///   - elevation: The route's grades, to compare within grade zones; without it there is no such comparison.
    ///   - heightCentimeters: The athlete's height, for the step length as a share of it.
    static func make(
        activity: Activity, duration: TimeInterval, elevation: ActivityElevation? = nil,
        heightCentimeters: Double? = nil
    ) -> [ActivityRunningMetric] {
        let gate = Gate(activity: activity)
        func readings(_ samples: [RunningDynamicsSample]?) -> [Reading] {
            (samples ?? []).map { Reading(time: $0.time, value: $0.value) }
        }
        let cadence = isStepCadence(activity.sport) || isPedalCadence(activity.sport)
            ? (activity.cadenceSamples ?? []).map { Reading(time: $0.time, value: $0.perMinute) } : []
        let dynamics = activity.runningDynamics
        let oscillation = readings(dynamics?.verticalOscillation)
        let step = readings(dynamics?.strideLength)
        // Each oscillation over the step length at its moment: 8 cm over 1.0 m is 8 %.
        let stepsByTime = step.sorted { $0.time < $1.time }
        let ratio: [Reading] = oscillation.compactMap { reading in
            nearest(in: stepsByTime, to: reading.time).flatMap { $0 > 0 ? Reading(time: reading.time, value: reading.value / $0) : nil }
        }
        let series: [(Kind, [Reading])] = [
            (isPedalCadence(activity.sport) ? .pedalCadence : .cadence, cadence), (.groundContactTime, readings(dynamics?.groundContactTime)),
            (.verticalOscillation, oscillation), (.stepLength, step), (.verticalRatio, ratio)
        ]
        var metrics = series.compactMap {
            make($0.0, readings: $0.1, activity: activity, gate: gate, duration: duration, elevation: elevation)
        }
        if let index = metrics.firstIndex(where: { $0.kind == .cadence }) {
            metrics[index].speedCheck = SpeedCheck.make(cadences: cadence, steps: step, gate: gate)
        }
        if let height = heightCentimeters, let index = metrics.firstIndex(where: { $0.kind == .stepLength }) {
            metrics[index].heightCentimeters = height
        }
        return metrics
    }

    private static func make(
        _ kind: Kind, readings: [Reading], activity: Activity, gate: Gate, duration: TimeInterval,
        elevation: ActivityElevation?
    ) -> ActivityRunningMetric? {
        let samples = readings
            .filter { $0.value.isFinite && $0.value > 0 && $0.time >= activity.start }
            .sorted { $0.time < $1.time }
        guard samples.count > 1 else { return nil }
        let elapsed = samples.map { $0.time.timeIntervalSince(activity.start) }
        let gap = ActivityChartData.gapThreshold(ofElapsed: elapsed)
        let end = max(duration, elapsed[elapsed.count - 1])
        let bucket = max(end / Double(ActivityChartData.maximumPoints), 1)

        var points: [Point] = []
        var segment = 0
        var bucketIndex = Int(elapsed[0] / bucket)
        var elapsedSum = 0.0, valueSum = 0.0, count = 0
        func flush() {
            guard count > 0 else { return }
            points.append(Point(elapsed: elapsedSum / Double(count), value: valueSum / Double(count), segment: segment))
            elapsedSum = 0
            valueSum = 0
            count = 0
        }
        for (index, sample) in samples.enumerated() {
            if index > 0, elapsed[index] - elapsed[index - 1] > gap {
                flush()
                segment += 1
            }
            let next = Int(elapsed[index] / bucket)
            if next != bucketIndex {
                flush()
                bucketIndex = next
            }
            elapsedSum += elapsed[index]
            valueSum += sample.value
            count += 1
        }
        flush()

        // The figures: the running moments only, each for how long it lasted (up to a window, so a pause isn't a long reading).
        var weighted: [(value: Double, weight: Double)] = []
        var moments: [Moment] = []
        for (index, sample) in samples.enumerated() where gate.isRunning(at: sample.time) {
            let next = index + 1 < samples.count ? samples[index + 1].time.timeIntervalSince(sample.time) : .infinity
            let weight = min(next, RunningDynamicsSample.windowSeconds)
            weighted.append((sample.value, weight))
            if let speed = nearest(in: gate.speeds, to: sample.time), speed >= minimumPaceSpeed {
                let grade = elevation?.grade(atElapsed: sample.time.timeIntervalSince(activity.start))
                moments.append(Moment(value: sample.value, weight: weight, speed: speed, grade: grade))
            }
        }
        guard let median = percentile(0.5, of: weighted), let low = percentile(0.1, of: weighted),
              let high = percentile(0.9, of: weighted)
        else { return nil }
        var metric = ActivityRunningMetric(
            kind: kind, points: points, duration: end, median: median, low: low, high: high,
            yDomain: domain(of: points.map(\.value), kind: kind), moments: moments)
        metric.bands = Bands(
            metric: metric.computePaceBands(in: .metric), imperial: metric.computePaceBands(in: .imperial),
            grade: metric.computeGradeBands())
        return metric
    }

    /// The `fraction` percentile of values counted for their weights: each value sits at the middle of its share of the
    /// total, between which the percentile is interpolated, so two equal readings have the mean for a median. `nil`
    /// for none.
    static func percentile(_ fraction: Double, of values: [(value: Double, weight: Double)]) -> Double? {
        let sorted = values.filter { $0.weight > 0 }.sorted { $0.value < $1.value }
        let total = sorted.reduce(0) { $0 + $1.weight }
        guard let first = sorted.first, let last = sorted.last, total > 0 else { return nil }
        var before = 0.0
        var previous: (position: Double, value: Double)?
        for item in sorted {
            let position = (before + item.weight / 2) / total
            if fraction <= position {
                guard let previous else { return first.value }
                let share = (fraction - previous.position) / (position - previous.position)
                return previous.value + (item.value - previous.value) * share
            }
            previous = (position, item.value)
            before += item.weight
        }
        return last.value
    }

    /// The axis for `values`: the readings with some room, rounded outwards, and at least the kind's span tall.
    private static func domain(of values: [Double], kind: Kind) -> ClosedRange<Double> {
        var low = values.min() ?? 0
        var high = values.max() ?? 0
        let short = kind.minimumSpan - (high - low)
        if short > 0 {
            low -= short / 2
            high += short / 2
        }
        let lower = (low / kind.rounding).rounded(.down) * kind.rounding
        let upper = (high / kind.rounding).rounded(.up) * kind.rounding
        return lower...max(upper, lower + kind.rounding)
    }
}

// MARK: Writing the values

extension ActivityRunningMetric {
    /// A value as a number and its unit, in the unit `system` writes: oscillation in inches and step length in feet
    /// for miles.
    func parts(_ value: Double, in system: DistanceSystem) -> (number: String, unit: String) {
        func number(_ value: Double, _ digits: Int) -> String { value.formatted(.number.precision(.fractionLength(digits))) }
        switch kind {
        case .cadence: return (number(value, 0), "spm")
        case .pedalCadence: return (number(value, 0), "rpm")
        case .groundContactTime: return (number(value, 0), "ms")
        case .verticalOscillation:
            return system == .metric ? (number(value, 1), "cm") : (number(value / 2.54, 1), "in")
        case .stepLength:
            return system == .metric ? (number(value, 2), "m") : (number(value / 0.3048, 2), "ft")
        case .verticalRatio: return (number(value, 1), "%")
        }
    }

    /// "168 spm", the value with its unit.
    /// The reading nearest to `elapsed` seconds since the start, for the line the pointer draws; `nil` without readings.
    func nearestPoint(to elapsed: TimeInterval) -> Point? {
        var low = 0, high = points.count
        while low < high {
            let middle = (low + high) / 2
            if points[middle].elapsed < elapsed { low = middle + 1 } else { high = middle }
        }
        let candidates = [low - 1, low].filter { points.indices.contains($0) }.map { points[$0] }
        return candidates.min { abs($0.elapsed - elapsed) < abs($1.elapsed - elapsed) }
    }

    func text(_ value: Double, in system: DistanceSystem) -> String {
        let parts = parts(value, in: system)
        return "\(parts.number) \(parts.unit)"
    }

    /// The median with its unit.
    func medianText(in system: DistanceSystem) -> String { text(median, in: system) }

    /// "160–176 spm", the range from the 10th to the 90th percentile with the unit once.
    func rangeText(in system: DistanceSystem) -> String {
        "\(parts(low, in: system).number)–\(text(high, in: system))"
    }

    /// "Median 168 steps a minute, from 160 to 176 for most of the run": what the chart says, for VoiceOver.
    func spokenSummary(in system: DistanceSystem) -> String {
        let unit: String
        switch kind {
        case .cadence: unit = "steps a minute"
        case .pedalCadence: unit = "revolutions a minute"
        case .groundContactTime: unit = "milliseconds"
        case .verticalOscillation: unit = system == .metric ? "centimetres" : "inches"
        case .stepLength: unit = system == .metric ? "metres" : "feet"
        case .verticalRatio: unit = "percent"
        }
        let rated = rating.map { ", rated \($0.rawValue.lowercased())" }
            ?? shareOfHeight.map { ", \($0.formatted(.number.precision(.fractionLength(0)))) percent of your height" } ?? ""
        return "Median \(parts(median, in: system).number) \(unit), from \(parts(low, in: system).number) to "
            + "\(parts(high, in: system).number) for most of the run\(rated)"
    }
}

// MARK: Rating

extension ActivityRunningMetric {
    /// How the median reads against the usual ranges for runners (IOS-132): the colour bands of Garmin's running
    /// dynamics gauges (its owner's manuals, the chest-strap ranges for oscillation and ratio), in metric units. Rough
    /// guidance, not a verdict: they are for a typical runner and ignore pace, which moves ground contact time and
    /// oscillation a lot (each pace band is rated too, so the part pace plays shows).
    enum Rating: String, Equatable, Sendable {
        case excellent = "Excellent"
        case good = "Good"
        case fair = "Fair"
        /// The poor end of a metric where more is better (cadence).
        case low = "Low"
        /// The poor end of a metric where less is better (contact time, oscillation, vertical ratio).
        case high = "High"
    }

    /// The rating of the median, or nil for step length (what suits a runner depends on their height and pace, and there is no
    /// source of ranges yet, IOS-154) and for a ride's cadence (it depends on the rider and the gear).
    var rating: Rating? { rating(of: median) }

    /// The rating of any value of this metric, such as the median of a pace band (IOS-152): the bands are the same at
    /// every pace, so a slow band can rate worse than the run did.
    func rating(of value: Double) -> Rating? {
        switch kind {
        case .cadence:
            value >= 185 ? .excellent : value >= 174 ? .good : value >= 163 ? .fair : .low
        case .groundContactTime:
            Self.lowerIsBetter(value, excellent: 218, good: 249, fair: 278)
        case .verticalOscillation:
            Self.lowerIsBetter(value, excellent: 6.4, good: 8.2, fair: 9.8)
        case .verticalRatio:
            Self.lowerIsBetter(value, excellent: 6.1, good: 7.5, fair: 8.7)
        case .stepLength, .pedalCadence:
            nil
        }
    }

    private static func lowerIsBetter(_ value: Double, excellent: Double, good: Double, fair: Double) -> Rating {
        value < excellent ? .excellent : value < good ? .good : value < fair ? .fair : .high
    }
}

// MARK: By pace

extension ActivityRunningMetric {
    /// The metrics that change with speed, and so are compared within a pace band (IOS-152). Cadence is left out: it is
    /// what the athlete sets, and the ratio is itself a share of the step.
    var isComparedByPace: Bool {
        switch kind {
        case .groundContactTime, .verticalOscillation, .stepLength: true
        case .cadence, .pedalCadence, .verticalRatio: false
        }
    }

    /// The median within one band of pace.
    struct PaceBand: Equatable, Sendable, Identifiable {
        /// The band's first pace, in seconds per kilometre or mile (the faster end).
        let fastest: Double
        /// The band's last pace, in the same unit.
        let slowest: Double
        /// The median of the readings in the band.
        let median: Double
        /// How long the readings in the band lasted, in seconds.
        let seconds: Double
        var id: Double { fastest }
    }

    /// The comparisons of a metric, worked out once: the pace bands in each system and the grade bands.
    struct Bands: Equatable, Sendable {
        var metric: [PaceBand] = []
        var imperial: [PaceBand] = []
        var grade: [GradeBand] = []
    }

    /// The width of a band, in seconds per kilometre or mile: 30 s/km, and 45 s/mi to be about as wide.
    static func bandWidth(in system: DistanceSystem) -> Double { system == .metric ? 30 : 45 }

    /// The least time a band needs to be shown: a minute of readings, or its median is one stride's luck.
    static let minimumBandSeconds = 60.0

    /// The median of the readings in each band of pace, fastest first, for the metrics compared by pace. Empty when
    /// fewer than two bands have enough readings: one band says what the headline does.
    func paceBands(in system: DistanceSystem) -> [PaceBand] {
        system == .metric ? bands.metric : bands.imperial
    }

    /// The bands of ``paceBands(in:)``, worked out from the moments.
    fileprivate func computePaceBands(in system: DistanceSystem) -> [PaceBand] {
        guard isComparedByPace else { return [] }
        let width = Self.bandWidth(in: system)
        let unitMeters = system == .metric ? 1000.0 : 1609.344
        var groups: [Int: [Moment]] = [:]
        for moment in moments {
            groups[Int((unitMeters / moment.speed / width).rounded(.down)), default: []].append(moment)
        }
        let bands: [PaceBand] = groups.sorted { $0.key < $1.key }.compactMap { index, group in
            let seconds = group.reduce(0) { $0 + $1.weight }
            guard seconds >= Self.minimumBandSeconds,
                  let median = Self.percentile(0.5, of: group.map { ($0.value, $0.weight) })
            else { return nil }
            return PaceBand(fastest: Double(index) * width, slowest: Double(index + 1) * width, median: median, seconds: seconds)
        }
        return bands.count >= 2 ? bands : []
    }
}

// MARK: By grade

extension ActivityRunningMetric {
    /// The median within one grade zone (IOS-152).
    struct GradeBand: Equatable, Sendable, Identifiable {
        let zone: ActivityGradeZone
        let median: Double
        /// How long the readings in the zone lasted, in seconds.
        let seconds: Double
        var id: Int { zone.rawValue }
    }

    /// The median within each grade zone, the steepest climb first, for the metrics compared by pace: on a climb the
    /// feet stay on the ground longer and the steps are shorter, so the flat is the fair comparison. Zones with under a
    /// minute of readings are left out, and so is the whole table unless two zones remain (a run on the flat says what
    /// the headline does). Empty without the route's grades.
    ///
    /// The zones are IOS-130's; whether they are the right ones is IOS-153.
    func gradeBands() -> [GradeBand] { bands.grade }

    /// The bands of ``gradeBands()``, worked out from the moments.
    fileprivate func computeGradeBands() -> [GradeBand] {
        guard isComparedByPace else { return [] }
        var groups: [ActivityGradeZone: [Moment]] = [:]
        for moment in moments {
            guard let grade = moment.grade else { continue }
            groups[ActivityGradeZone(grade: grade), default: []].append(moment)
        }
        let bands: [GradeBand] = groups.sorted { $0.key.rawValue > $1.key.rawValue }.compactMap { zone, group in
            let seconds = group.reduce(0) { $0 + $1.weight }
            guard seconds >= Self.minimumBandSeconds,
                  let median = Self.percentile(0.5, of: group.map { ($0.value, $0.weight) })
            else { return nil }
            return GradeBand(zone: zone, median: median, seconds: seconds)
        }
        return bands.count >= 2 ? bands : []
    }
}

// MARK: Speed check

extension ActivityRunningMetric {
    /// Whether the speed fits the cadence and the step length (IOS-152): a speed is a cadence of steps a minute times the
    /// step length, so a cadence counted in strides (half the steps) or a step length that is a stride (twice a step)
    /// doesn't fit.
    enum SpeedCheck: Equatable, Sendable {
        /// The speed the cadence and step length give is within a fifth of the measured speed.
        case fits
        /// The cadence and step length give about half the speed: the cadence is probably strides, not steps.
        case cadenceInStrides
        /// They give about twice the speed: the step length is probably a stride.
        case stepLengthInStrides
        /// They give another speed than the one measured.
        case differs

        /// The speed the cadence and step length give, over the measured one, that counts as fitting.
        static let fitRange = 0.8...1.2

        /// A line for the cadence card when the speed doesn't fit; `nil` when it does.
        var note: String? {
            switch self {
            case .fits: nil
            case .cadenceInStrides: "The cadence and step length give half the speed: the cadence may be strides, not steps."
            case .stepLengthInStrides: "The cadence and step length give twice the speed: the step length may be a stride."
            case .differs: "The cadence and step length don't match the speed."
            }
        }

        /// The check for the running moments that have a cadence, a step length and a speed, or `nil` for under a
        /// minute of them.
        fileprivate static func make(cadences: [Reading], steps: [Reading], gate: Gate) -> SpeedCheck? {
            let steps = steps.sorted { $0.time < $1.time }
            let sorted = cadences.filter { $0.value > 0 }.sorted { $0.time < $1.time }
            var ratios: [(value: Double, weight: Double)] = []
            for (index, cadence) in sorted.enumerated() where gate.isRunning(at: cadence.time) {
                guard let step = ActivityRunningMetric.nearest(in: steps, to: cadence.time), step > 0,
                      let speed = ActivityRunningMetric.nearest(in: gate.speeds, to: cadence.time),
                      speed >= ActivityRunningMetric.minimumPaceSpeed
                else { continue }
                let next = index + 1 < sorted.count ? sorted[index + 1].time.timeIntervalSince(cadence.time) : .infinity
                ratios.append((cadence.value / 60 * step / speed, min(next, RunningDynamicsSample.windowSeconds)))
            }
            guard ratios.reduce(0, { $0 + $1.weight }) >= ActivityRunningMetric.minimumBandSeconds,
                  let ratio = ActivityRunningMetric.percentile(0.5, of: ratios)
            else { return nil }
            switch ratio {
            case fitRange: return .fits
            case 0.4...0.6: return .cadenceInStrides
            case 1.7...2.3: return .stepLengthInStrides
            default: return .differs
            }
        }
    }
}

// MARK: Step length over height

extension ActivityRunningMetric {
    /// The median step length as a share of the athlete's height, in percent (IOS-154): a step is about 60–70 % of the
    /// height at a running pace and shortens as the pace falls, so it is shown without a rating. `nil` for the other
    /// metrics and without a height.
    var shareOfHeight: Double? {
        guard kind == .stepLength, let heightCentimeters, heightCentimeters > 0 else { return nil }
        // Metres to centimetres, then a percent.
        return median * 10_000 / heightCentimeters
    }
}
