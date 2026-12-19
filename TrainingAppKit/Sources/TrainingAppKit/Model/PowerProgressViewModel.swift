import Foundation
import Observation
import TrainingCore
import os

/// The Power Progress screen's data (IOS-188): the threshold power, the aerobic line and the watts per metre a second
/// of one sport and power source, a point a week.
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
    private(set) var points: [WeeklyPowerThreshold] = []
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
    var threshold: [Point] { series { $0.chosen?.watts } }
    /// The threshold power per kilogram of body mass on each week's day, in watts per kilogram (IOS-188). A week without a
    /// body mass reading leaves a gap, so the graph is empty without any.
    var thresholdPerKilogram: [Point] {
        points.compactMap { point in
            guard let watts = point.estimation.chosen?.watts, let mass = model.athlete.bodyMassKilograms(asOf: point.date)
            else { return nil }
            return Point(date: point.date, value: watts / mass)
        }
    }
    /// The power at the top of heart-rate zone 2, in watts: the aerobic fitness line.
    var aerobic: [Point] { series { $0.aerobicWatts } }
    /// The watts per metre a second on flat ground: the running economy line. Empty for cycling.
    var economy: [Point] { sport == .running ? series { $0.wattsPerMeterPerSecond } : [] }

    /// Whether any graph has a point.
    var hasData: Bool { !threshold.isEmpty || !aerobic.isEmpty || !economy.isEmpty }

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
