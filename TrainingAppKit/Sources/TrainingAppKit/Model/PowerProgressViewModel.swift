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
    /// The speed at the top of heart-rate zone 2 on flat ground, in kilometres an hour (IOS-189): how fast easy running is at
    /// a fixed effort. Unlike the watts, which Apple works out from the pace and the mass, it rises with aerobic fitness.
    /// Empty for cycling.
    private(set) var aerobicSpeed: [Point] = []
    /// The watts per metre a second per kilogram on flat ground, in watts per kilogram and metre a second (IOS-189): the
    /// economy line without the weight. Empty for cycling.
    private(set) var economyPerKilogram: [Point] = []
    /// Whether the threshold graph has points but the per-kilogram one has none, because Health gave no body mass: the
    /// screen says so rather than leaving the graph out silently.
    var lacksBodyMass: Bool { !threshold.isEmpty && thresholdPerKilogram.isEmpty }
    /// The watts per metre a second on flat ground: the running economy line. Empty for cycling.
    var economy: [Point] { sport == .running ? series { $0.wattsPerMeterPerSecond } : [] }

    /// Whether any graph has a point.
    var hasData: Bool { !threshold.isEmpty || !aerobic.isEmpty || !economy.isEmpty || !aerobicSpeed.isEmpty }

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
        aerobicSpeed = sport == .running ? series { $0.aerobicSpeed.map { $0 * 3.6 } } : []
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
        } catch {
            guard request == loadCount else { return }
            Self.logger.error("Power progress failed: \(error.localizedDescription, privacy: .public)")
            points = []
            loadFailed = true
        }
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
