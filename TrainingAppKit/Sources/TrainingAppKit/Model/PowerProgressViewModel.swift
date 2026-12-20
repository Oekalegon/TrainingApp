import Foundation
import Observation
import TrainingCore
import os

/// The Power Progress screen's data (IOS-188): the threshold power, the threshold per kilogram, the aerobic line and the
/// watts per metre a second of one sport and power source, a point a week.
///
/// The points come from the kit's weekly estimates (`TrainingModel.powerProgress`), so what the graphs show is what the
/// automatic threshold update (IOS-187) reasons from. A week without enough runs leaves a gap rather than a made-up
/// value.
@Observable
@MainActor
final class PowerProgressViewModel {
    /// One point of a graph.
    struct Point: Identifiable, Equatable {
        let date: Date
        let value: Double
        var id: Date { date }
    }

    /// The sports with power zones, in the order the picker shows them.
    static let sports: [Sport] = [.running, .cycling]
    /// How many weekly points the graphs show: about half a year.
    static let weeks = 26

    private static let logger = Logger(subsystem: "TrainingApp", category: "PowerProgress")

    private let model: TrainingModel
    private var loadCount = 0

    /// The sport shown. Changing it moves the source to the one assumed for the new sport when the old one doesn't fit it.
    var sport: Sport = .running {
        didSet {
            if !sources.contains(source) { source = .assumed(for: sport) }
        }
    }
    /// The kind of device whose power is shown.
    var source: PowerSource = .assumed(for: .running)
    /// The weekly points last loaded for ``sport`` and ``source``, oldest first.
    private(set) var points: [WeeklyPowerThreshold] = [] {
        didSet { rebuildSeries() }
    }
    /// Whether the points are being read.
    private(set) var isLoading = false
    /// Whether the last read failed.
    private(set) var loadFailed = false

    init(model: TrainingModel) {
        self.model = model
    }

    /// The sources of ``sport``'s power: the Watch and Stryd for running, a power meter for cycling.
    var sources: [PowerSource] {
        sport == .cycling ? [.powerMeter] : [.appleWatch, .stryd]
    }

    /// The threshold power the estimates chose, in watts.
    private(set) var threshold: [Point] = []
    /// The threshold power per kilogram of body mass on each week's day, in watts per kilogram (IOS-188). A week without a
    /// body mass reading leaves a gap, so the graph is empty without any. Worked out when the points are read, with the
    /// body mass the profile held then, so a screen that is drawn many times doesn't look the mass up again for every
    /// week each time.
    private(set) var thresholdPerKilogram: [Point] = []
    /// The power at the top of heart-rate zone 2, in watts: the aerobic fitness line.
    private(set) var aerobic: [Point] = []
    /// The aerobic power per kilogram of body mass on each week's day, in watts per kilogram (IOS-189): the aerobic line
    /// without the weight, which Apple's watts follow.
    private(set) var aerobicPerKilogram: [Point] = []
    /// The pace at the top of heart-rate zone 2 on flat ground, in seconds per kilometre (IOS-189): how fast easy running is
    /// at a fixed effort. Unlike the watts, which Apple works out from the pace and the mass, it gets faster (a smaller
    /// number) with aerobic fitness. Empty for cycling.
    private(set) var aerobicPace: [Point] = []
    /// The pace of the fastest 5 km stretch inside any run of the last six weeks, in seconds per kilometre, a point a week
    /// (IOS-189). Running only. It needs no power or heart rate, so snow, weight or a new watch don't bend it.
    private(set) var bestFiveKilometers: [Point] = []
    /// The same for 10 km.
    private(set) var bestTenKilometers: [Point] = []
    /// The watts per metre a second per kilogram on flat ground, in watts per kilogram and metre a second (IOS-189): the
    /// economy line without the weight. Empty for cycling.
    private(set) var economyPerKilogram: [Point] = []
    /// Whether the threshold graph has points but the per-kilogram one has none, because Health gave no body mass: the
    /// screen says so rather than leaving the graph out silently.
    var lacksBodyMass: Bool { !threshold.isEmpty && thresholdPerKilogram.isEmpty }
    /// The watts per metre a second on flat ground: the running economy line. Empty for cycling.
    var economy: [Point] { sport == .running ? series { $0.wattsPerMeterPerSecond } : [] }

    /// Whether any graph has a point.
    var hasData: Bool { !threshold.isEmpty || !aerobic.isEmpty || !economy.isEmpty || !aerobicPace.isEmpty
            || !bestFiveKilometers.isEmpty || !bestTenKilometers.isEmpty
    }

    private func rebuildSeries() {
        threshold = series { $0.chosen?.watts }
        aerobic = series { $0.aerobicWatts }
        let athlete = model.athlete
        func perKilogram(_ value: (PowerThresholdEstimation) -> Double?) -> [Point] {
            points.compactMap { point in
                guard let watts = value(point.estimation), let mass = athlete.bodyMassKilograms(asOf: point.date)
                else { return nil }
                return Point(date: point.date, value: watts / mass)
            }
        }
        thresholdPerKilogram = perKilogram { $0.chosen?.watts }
        aerobicPerKilogram = perKilogram { $0.aerobicWatts }
        economyPerKilogram = sport == .running ? perKilogram { $0.wattsPerMeterPerSecond } : []
        aerobicPace = sport == .running ? series { $0.aerobicSpeed.flatMap { $0 > 0 ? 1_000 / $0 : nil } } : []
    }

    private func series(_ value: (PowerThresholdEstimation) -> Double?) -> [Point] {
        points.compactMap { point in value(point.estimation).map { Point(date: point.date, value: $0) } }
    }

    /// Reads the points for the current sport and source. A read that finishes after the sport or source changed is
    /// dropped, so a slow one can't show another sport's graph.
    ///
    /// - Parameter today: The day of the last point.
    func load(asOf today: Date = .now) async {
        loadCount += 1
        let request = loadCount
        let (sport, source) = (self.sport, self.source)
        isLoading = true
        defer { if request == loadCount { isLoading = false } }
        do {
            let result = try await model.powerProgress(sport: sport, source: source, weeks: Self.weeks, asOf: today)
            guard request == loadCount else { return }
            points = result
            loadFailed = false
            await loadBestEfforts(request: request, sport: sport, today: today)
        } catch {
            guard request == loadCount else { return }
            Self.logger.error("Power progress failed: \(error.localizedDescription, privacy: .public)")
            points = []
            loadFailed = true
        }
    }

    /// Reads the best 5 km and 10 km stretches for running. A failed read leaves those two graphs empty and is logged,
    /// since the power graphs don't depend on it.
    private func loadBestEfforts(request: Int, sport: Sport, today: Date) async {
        guard sport == .running else {
            bestFiveKilometers = []
            bestTenKilometers = []
            return
        }
        do {
            let five = try await model.bestEffortProgress(distance: .kilometers5, weeks: Self.weeks, asOf: today)
            let ten = try await model.bestEffortProgress(distance: .kilometers10, weeks: Self.weeks, asOf: today)
            guard request == loadCount else { return }
            bestFiveKilometers = five.map { Point(date: $0.date, value: $0.secondsPerKilometer) }
            bestTenKilometers = ten.map { Point(date: $0.date, value: $0.secondsPerKilometer) }
        } catch {
            guard request == loadCount else { return }
            Self.logger.error("Best efforts failed: \(error.localizedDescription, privacy: .public)")
            bestFiveKilometers = []
            bestTenKilometers = []
        }
    }

    /// The y-axis range of a graph: the values with a tenth of their spread above and below, not down from zero, so a few
    /// percent of change is visible. A flat or single-point graph gets 2 % of its size, so the range is never empty or
    /// upside down, also for the negative values a pace graph plots (faster is higher).
    static func domain(_ points: [Point]) -> ClosedRange<Double> {
        let values = points.map(\.value)
        guard let low = values.min(), let high = values.max() else { return 0...1 }
        let pad = max((high - low) * 0.1, max(abs(high), abs(low)) * 0.02, 0.001)
        return (low - pad)...(high + pad)
    }

    /// What VoiceOver says for a pace graph: the faster end and the slower end are not what matters, where it started and
    /// where it is now are.
    ///
    /// - Parameters:
    ///   - name: What the graph shows.
    ///   - points: The graph's points, in seconds per kilometre.
    ///   - measure: How the athlete reads a pace.
    static func paceSummary(_ name: String, _ points: [Point], measure: ActivityPaceMeasure) -> String {
        guard let first = points.first, let last = points.last else { return "\(name): no data" }
        let from = measure.figureText(measure.value(secondsPerKilometer: first.value))
        let to = measure.text(measure.value(secondsPerKilometer: last.value))
        return points.count == 1 ? "\(name): \(to)" : "\(name): from \(from) to \(to) over \(points.count) weeks"
    }

    /// What VoiceOver says for a graph: where it started and where it is now.
    ///
    /// - Parameters:
    ///   - name: What the graph shows, e.g. "Threshold power".
    ///   - points: The graph's points.
    ///   - unit: The unit after each value, e.g. "watts".
    ///   - decimals: How many decimals to speak.
    static func summary(_ name: String, _ points: [Point], unit: String, decimals: Int = 0) -> String {
        guard let first = points.first, let last = points.last else { return "\(name): no data" }
        let format = "%.\(decimals)f"
        let from = String(format: format, first.value)
        let to = String(format: format, last.value)
        return points.count == 1
            ? "\(name): \(to) \(unit)"
            : "\(name): from \(from) to \(to) \(unit) over \(points.count) weeks"
    }
}
