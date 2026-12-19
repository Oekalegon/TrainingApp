import Foundation
import TrainingCore

/// The power card and its detail screen (IOS-131): running or cycling power over time, with the average, the maximum
/// held for 10 seconds and the normalized power (`PowerStats`), and how long was spent at each power.
///
/// With a threshold power on the athlete's profile for the sport and the power's source (IOS-180, IOS-184) the line is
/// drawn in shades of the power pink, one per zone, and ``zoneRows`` gives the time in each zone. Without one the line
/// has a single colour, like pace. The zones are those in effect when the activity started
/// (`AthleteProfile.powerZoneModel(for:source:asOf:)`), not today's. The source is `Activity.powerSource`; until it is
/// read, ``PowerSource/assumed(for:)`` stands in.
public struct ActivityPower: Equatable, Sendable {
    /// One point of the line.
    public struct Point: Equatable, Sendable {
        /// Seconds since the activity began.
        public let elapsed: TimeInterval
        /// The power in watts.
        public let watts: Double
        /// The stretch between two pauses it belongs to: the line breaks between segments.
        public let segment: Int
        /// The zone the power falls in, from 1; `nil` when the athlete has no zones for the sport.
        public let zone: Int?
    }

    /// An unbroken stretch of the line in one zone, as the heart rate's runs are. Where the zone changes the two runs
    /// share the point between them, so the colours meet.
    public struct Run: Equatable, Sendable, Identifiable {
        public let id: Int
        /// The zone of the run; `nil` when the athlete has no zones for the sport.
        public let zone: Int?
        public let points: [Point]
    }

    /// One zone's row of the time in zone table: its watt range and the time spent in it.
    public struct ZoneRow: Equatable, Sendable, Identifiable {
        public var id: Int { number }
        public let number: Int
        public let name: String
        /// The lowest power in the zone, in watts.
        public let lowerWatts: Double
        /// The power the zone ends below, in watts; `nil` for the top zone.
        public let upperWatts: Double?
        public let seconds: TimeInterval
        /// The zone's share of the time in all zones.
        public let fraction: Double

        /// "200–225 W", "< 200 W" for the first zone, or "> 288 W" for the top one.
        public var rangeText: String {
            switch (lowerWatts > 0, upperWatts) {
            case (true, let upper?): "\(ActivityPower.wattsNumber(lowerWatts))–\(ActivityPower.wattsText(upper))"
            case (false, let upper?): "< \(ActivityPower.wattsText(upper))"
            case (_, nil): "> \(ActivityPower.wattsText(lowerWatts))"
            }
        }

        public var percentText: String { fraction.formatted(.percent.precision(.fractionLength(0))) }
    }

    /// One bin of the histogram: its lower end and the minutes spent in it.
    public struct Bin: Equatable, Sendable {
        public let watts: Double
        public let minutes: Double
    }

    /// The readings averaged down to at most ``ActivityChartData/maximumPoints``, in time order.
    public let points: [Point]
    /// The activity's duration in seconds: the time axis runs from 0 to this, like the other charts.
    public let duration: TimeInterval
    /// The average, maximum and normalized power.
    public let stats: PowerStats
    /// The histogram's bins from the lowest power to the highest, every ``binWatts`` and those without time too, with
    /// a bin of zero either side so the line falls to the axis.
    public let bins: [Bin]
    /// How wide a histogram bin is, in watts.
    public let binWatts: Double
    /// The points alone in their segment (a reading between two pauses), which the chart draws as dots since a line
    /// needs two points. Worked out once here rather than in the chart's `body`.
    public let lonePoints: [Point]
    /// The line cut where the zone changes or the recording paused, for drawing it in the zones' shades.
    public let runs: [Run]
    /// A row for each zone, reached or not; empty without zones for the sport or without time in them.
    public let zoneRows: [ZoneRow]
    /// How many zones the athlete's scheme has, for shading; 0 without zones.
    public let zoneCount: Int
    /// How far the heart rate drifted up against the power from the first half to the second (IOS-188); `nil` for an
    /// activity shorter than an hour or without heart rate in both halves.
    public let decoupling: PowerDecoupling?
    /// The athlete's body mass in kilograms on the day of the activity (IOS-188), the latest reading on or before it, so
    /// the watts per kilogram of an old run doesn't change with today's weight. A run from before the first reading gets
    /// the first one; `nil` without a reading.
    public let bodyMassKilograms: Double?

    /// The power of `activity`, or `nil` when it has fewer than two readings.
    ///
    /// - Parameters:
    ///   - activity: The completed activity.
    ///   - duration: Where the other charts' time axis ends, so they line up.
    ///   - athlete: Supplies the threshold power in effect on `activity.start`; its zones colour the line.
    public static func make(activity: Activity, duration: TimeInterval, athlete: AthleteProfile) -> ActivityPower? {
        let samples = (activity.powerSamples ?? [])
            .filter { $0.watts.isFinite && $0.watts >= 0 && $0.time >= activity.start }
            .sorted { $0.time < $1.time }
        guard samples.count > 1, let stats = PowerStats(samples: samples) else { return nil }
        let elapsed = samples.map { $0.time.timeIntervalSince(activity.start) }
        let end = max(duration, elapsed[elapsed.count - 1])
        let binWatts = activity.sport == .cycling ? 20.0 : 10.0
        let model = athlete.powerZoneModel(
            for: activity.sport, source: activity.powerSource ?? .assumed(for: activity.sport), asOf: activity.start)
        let line = points(samples, elapsed: elapsed, end: end).map {
            Point(elapsed: $0.elapsed, watts: $0.watts, segment: $0.segment, zone: model?.zone(forWatts: $0.watts)?.number)
        }
        let counts = Dictionary(line.map { ($0.segment, 1) }, uniquingKeysWith: +)
        return ActivityPower(
            points: line, duration: end, stats: stats, bins: bins(samples, binWatts: binWatts), binWatts: binWatts,
            lonePoints: line.filter { counts[$0.segment] == 1 }, runs: runs(of: line),
            zoneRows: zoneRows(of: samples, model: model), zoneCount: model?.zones.count ?? 0,
            decoupling: PowerDecouplingCalculator().decoupling(of: activity),
            bodyMassKilograms: athlete.bodyMassKilograms(asOf: activity.start))
    }

    /// `line` cut into runs of one zone. A new run starts from the last point of the one before, so the colours meet;
    /// a pause starts one afresh.
    private static func runs(of line: [Point]) -> [Run] {
        var runs: [Run] = []
        var current: [Point] = []
        var currentZone: Int?
        func flush() {
            if !current.isEmpty { runs.append(Run(id: runs.count, zone: currentZone, points: current)) }
        }
        for point in line {
            guard let last = current.last, last.segment == point.segment else {
                flush()
                current = [point]
                currentZone = point.zone
                continue
            }
            if point.zone == currentZone {
                current.append(point)
            } else if current.count == 1 {
                // Only the shared point so far: the run takes the zone of the points that follow.
                currentZone = point.zone
                current.append(point)
            } else {
                flush()
                current = [last, point]
                currentZone = point.zone
            }
        }
        flush()
        return runs
    }

    /// The time in each zone, empty without a model or without any time in it.
    private static func zoneRows(of samples: [PowerSample], model: PowerZoneModel?) -> [ZoneRow] {
        guard let model else { return [] }
        let seconds = model.secondsInZones(of: samples)
        let total = seconds.reduce(0, +)
        guard total > 0 else { return [] }
        return model.zones.map {
            ZoneRow(
                number: $0.number, name: $0.name, lowerWatts: $0.lowerWatts, upperWatts: $0.upperWatts,
                seconds: seconds[$0.number - 1], fraction: seconds[$0.number - 1] / total)
        }
    }

    /// The samples averaged into buckets of `end / maximumPoints` seconds (at least one), a new segment after a pause.
    private static func points(_ samples: [PowerSample], elapsed: [TimeInterval], end: TimeInterval) -> [Point] {
        let gap = ActivityChartData.gapThreshold(ofElapsed: elapsed)
        let bucket = max(end / Double(ActivityChartData.maximumPoints), 1)
        var points: [Point] = []
        var segment = 0
        var bucketIndex = Int(elapsed[0] / bucket)
        var elapsedSum = 0.0, wattsSum = 0.0, count = 0
        func flush() {
            guard count > 0 else { return }
            points.append(Point(elapsed: elapsedSum / Double(count), watts: wattsSum / Double(count), segment: segment, zone: nil))
            (elapsedSum, wattsSum, count) = (0, 0, 0)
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
            wattsSum += sample.watts
            count += 1
        }
        flush()
        return points
    }

    /// Each sample counts for its window (``PowerSample/windowSeconds``). Readings above the 99th percentile of the
    /// time (a spike) are left out, so they don't stretch the axis; zeros (coasting) are kept.
    private static func bins(_ samples: [PowerSample], binWatts: Double) -> [Bin] {
        let sorted = samples.map(\.watts).sorted()
        // The lowest power with 99 % of the time at or below it: of a hundred samples the highest is left out, of
        // fewer none is.
        let upper = sorted[max(0, Int((Double(sorted.count) * 0.99).rounded(.up)) - 1)]
        let first = (sorted[0] / binWatts).rounded(.down)
        let last = (upper / binWatts).rounded(.down)
        var totals = [Double](repeating: 0, count: Int(last - first) + 1)
        for watts in sorted where watts <= upper {
            let index = Int((watts / binWatts).rounded(.down) - first)
            if totals.indices.contains(index) { totals[index] += PowerSample.windowSeconds }
        }
        var bins = first > 0 ? [Bin(watts: (first - 1) * binWatts, minutes: 0)] : []
        for (index, seconds) in totals.enumerated() {
            bins.append(Bin(watts: (first + Double(index)) * binWatts, minutes: seconds / 60))
        }
        bins.append(Bin(watts: (last + 1) * binWatts, minutes: 0))
        return bins
    }

    /// The power axis: from zero, as coasting is zero, up to the highest point rounded up to 50 W (at least 100 W).
    public var yDomain: ClosedRange<Double> {
        let high = points.map(\.watts).max() ?? 0
        return 0...max(((high + 10) / 50).rounded(.up) * 50, 100)
    }

    /// The histogram's axis, in watts: the bins' range and a bin's room past the last.
    public var histogramDomain: ClosedRange<Double> {
        (bins.first?.watts ?? 0)...((bins.last?.watts ?? 0) + binWatts)
    }

    /// A stretch of the histogram's axis in one zone.
    public struct ZoneSpan: Equatable, Sendable, Identifiable {
        public var id: Int { zone ?? 0 }
        /// The zone from 1; `nil` for the one stretch over the whole axis when the athlete has no zones.
        public let zone: Int?
        public let lower: Double
        public let upper: Double
    }

    /// The zones' stretches of ``histogramDomain``, clipped to it and those outside it left out; one stretch over all
    /// of it without zones. The histogram colours each stretch and draws a line where one meets the next.
    public var histogramZoneSpans: [ZoneSpan] {
        let domain = histogramDomain
        guard !zoneRows.isEmpty else { return [ZoneSpan(zone: nil, lower: domain.lowerBound, upper: domain.upperBound)] }
        return zoneRows.compactMap { row in
            let lower = max(row.lowerWatts, domain.lowerBound)
            let upper = min(row.upperWatts ?? domain.upperBound, domain.upperBound)
            return lower < upper ? ZoneSpan(zone: row.number, lower: lower, upper: upper) : nil
        }
    }

    /// The height of the histogram's curve at `watts`, in minutes: between the centres of the two bins around it.
    public func histogramMinutes(at watts: Double) -> Double {
        let centres = bins.map { ($0.watts + binWatts / 2, $0.minutes) }
        guard let after = centres.firstIndex(where: { $0.0 >= watts }) else { return centres.last?.1 ?? 0 }
        guard after > 0 else { return centres[0].1 }
        let (x0, y0) = centres[after - 1], (x1, y1) = centres[after]
        return y0 + (y1 - y0) * (watts - x0) / (x1 - x0)
    }

    /// The reading closest in time to `elapsed`, for the readout under a drag; `nil` without readings.
    public func nearestPoint(to elapsed: TimeInterval) -> Point? {
        points.min { abs($0.elapsed - elapsed) < abs($1.elapsed - elapsed) }
    }

    /// "245", a power rounded to the watt, for a figure with "W" after it.
    static func wattsNumber(_ watts: Double) -> String {
        "\(Int(watts.rounded()))"
    }

    /// "245 W", as a readout or VoiceOver says it.
    static func wattsText(_ watts: Double) -> String {
        "\(wattsNumber(watts)) W"
    }

    /// What VoiceOver hears for the histogram: where most of the time was spent and the range it covers, and the power
    /// marked on it, if any ("most time at 240 to 250 W, from 180 to 340 W").
    func spokenHistogram(marking markerWatts: Double? = nil) -> String {
        let withTime = bins.filter { $0.minutes > 0 }
        guard let most = withTime.max(by: { $0.minutes < $1.minutes }), let low = withTime.first, let high = withTime.last
        else { return "No power readings" }
        let peak = "most time at \(Self.wattsNumber(most.watts)) to \(Self.wattsText(most.watts + binWatts))"
        let range = "from \(Self.wattsNumber(low.watts)) to \(Self.wattsText(high.watts + binWatts))"
        return [peak, range, markerWatts.map { "marked at \(Self.wattsText($0))" }].compactMap { $0 }.joined(separator: ", ")
    }

    /// The average power per kilogram of body mass, in watts; `nil` without a body mass.
    public var averageWattsPerKilogram: Double? { bodyMassKilograms.map { stats.averageWatts / $0 } }

    /// The normalized power per kilogram of body mass, in watts; `nil` without a body mass or a normalized power.
    public var normalizedWattsPerKilogram: Double? {
        guard let bodyMassKilograms, let normalized = stats.normalizedWatts else { return nil }
        return normalized / bodyMassKilograms
    }

    /// "3.4 W/kg" for `value`, to one decimal.
    public static func wattsPerKilogramText(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(1)))) W/kg"
    }

    /// "3.4 watts per kilogram" for `value`, for VoiceOver, which would read "W/kg" letter by letter.
    public static func spokenWattsPerKilogram(_ value: Double) -> String {
        "\(value.formatted(.number.precision(.fractionLength(1)))) watts per kilogram"
    }

    /// The caption as VoiceOver should read it, e.g. "3.4 watts per kilogram on average, at 68 kilograms"; `nil` without
    /// a body mass.
    public var spokenPerKilogramCaption: String? {
        guard let bodyMassKilograms, let average = averageWattsPerKilogram else { return nil }
        let mass = bodyMassKilograms.formatted(.number.precision(.fractionLength(0...1)))
        return "\(Self.spokenWattsPerKilogram(average)) on average, at \(mass) kilograms"
    }

    /// The card's caption: the average power per kilogram and the mass it is over, e.g. "3.4 W/kg average · 68 kg", or
    /// `nil` without a body mass.
    public var perKilogramCaption: String? {
        guard let bodyMassKilograms, let average = averageWattsPerKilogram else { return nil }
        let mass = bodyMassKilograms.formatted(.number.precision(.fractionLength(0...1)))
        return "\(Self.wattsPerKilogramText(average)) average · \(mass) kg"
    }

    /// The decoupling as a percentage, e.g. "3.2 %", or `nil` without one.
    public var decouplingText: String? {
        decoupling.map { "\($0.percent.formatted(.number.precision(.fractionLength(1)))) %" }
    }

    /// What the decoupling means in a sentence, or `nil` without one: under 5 % is the usual sign of a good aerobic
    /// base for that duration, more means the heart rate drifted up at the same effort.
    public var decouplingMeaning: String? {
        guard let decoupling else { return nil }
        if decoupling.percent < 5 { return "Your heart rate stayed close to your power. Under 5 % on a long easy run is a good sign for your aerobic base." }
        return "Your heart rate rose against your power. Fatigue, heat or starting too fast can do that."
    }

    /// What VoiceOver hears for the line: the average, maximum and normalized power.
    var spokenSummary: String {
        var parts = ["average \(Self.wattsText(stats.averageWatts))", "maximum \(Self.wattsText(stats.maximumWatts))"]
        if let normalized = stats.normalizedWatts { parts.append("normalized \(Self.wattsText(normalized))") }
        return parts.joined(separator: ", ")
    }
}
