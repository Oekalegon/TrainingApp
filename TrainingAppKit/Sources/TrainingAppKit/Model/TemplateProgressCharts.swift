import Foundation
import TrainingCore

/// The progression of a done activity's template as the activity screen's planned workout card draws it (IOS-134): a
/// point for each time the athlete did the template with similar settings, in grade-adjusted pace and in average power, over the date it was done.
///
/// The figures come from the kit's ``TemplateProgression``, which does the matching (same template, every parameter within
/// 20 %). Each graph needs at least two points to be a progression; a series with fewer is left out, and with neither there
/// are no charts at all (``init(progression:thisActivityID:measure:)`` returns `nil`). When the plan is itself done, its own
/// run is marked in each graph.
struct TemplateProgressCharts: Equatable {
    /// One run of the template.
    struct Point: Identifiable, Equatable {
        /// The activity's id.
        let id: UUID
        /// When the run was done.
        let date: Date
        /// Seconds per kilometre for the pace graph, watts for the power graph.
        let value: Double
        /// Whether this is the run of the plan being shown.
        let isThisRun: Bool
    }

    /// The fewest points a graph needs.
    static let minimumPoints = 2

    /// The grade-adjusted pace of each run, in seconds per kilometre, oldest first; empty without enough runs.
    let pace: [Point]
    /// The average power of each run, in watts, oldest first; empty without enough runs.
    let power: [Point]
    /// How the pace is written, for the workout's sport.
    let measure: ActivityPaceMeasure?
    /// How many runs the progression found, whichever figures they have.
    let runCount: Int

    /// The charts of `progression`, or `nil` when neither figure has two runs.
    ///
    /// - Parameters:
    ///   - progression: The runs of the template, from `TrainingModel.templateProgression(for:)`.
    ///   - thisActivityID: The activity that completed the shown plan, to mark; `nil` for a plan not done yet.
    ///   - measure: How to write the pace; `nil` for a sport without a pace, which leaves the pace graph out.
    init?(progression: TemplateProgression, thisActivityID: UUID?, measure: ActivityPaceMeasure?) {
        func points(_ value: (TemplateProgression.Entry) -> Double?) -> [Point] {
            let found = progression.entries.compactMap { entry in
                value(entry).map { Point(id: entry.activityID, date: entry.date, value: $0, isThisRun: entry.activityID == thisActivityID) }
            }
            return found.count >= Self.minimumPoints ? found : []
        }
        self.pace = measure == nil ? [] : points(\.gradeAdjustedSecondsPerKilometer)
        self.power = points(\.averageWatts)
        self.measure = measure
        self.runCount = progression.entries.count
        guard !pace.isEmpty || !power.isEmpty else { return nil }
    }

    /// What the Other Times section says when a workout made from a template has no graphs: how many earlier runs were
    /// found and why that is not enough, so a missing graph can be told from a missing run. Only runs linked to a plan can be
    /// found, which the line says, since a run imported without a plan has no template. The run being shown is one of them
    /// when it has altitude or power, so none found means it has neither.
    ///
    /// - Parameter progression: What the kit found for the workout.
    static func hint(for progression: TemplateProgression) -> String {
        let percent = Int((TemplateProgression.defaultTolerance * 100).rounded())
        switch progression.entries.count {
        case 0:
            return "No run of this workout with similar settings (every setting within \(percent) %) has altitude or power "
                + "data. Only runs done as a plan count."
        case 1:
            return "1 earlier run of this workout with similar settings found. The graphs start at \(minimumPoints) runs."
        case let count:
            return "\(count) earlier runs found, but not \(minimumPoints) with altitude or power, which the graphs need."
        }
    }

    /// The pace points as plotted: faster is higher, so a pace in seconds is negated, as the other pace graphs do.
    var plottedPace: [Point] {
        guard let measure else { return [] }
        return pace.map {
            Point(id: $0.id, date: $0.date, value: measure.plotted(measure.value(secondsPerKilometer: $0.value)), isThisRun: $0.isThisRun)
        }
    }

    /// What the footer says the graphs are made of.
    var basis: String {
        let runs = runCount == 1 ? "1 run" : "\(runCount) runs"
        let percent = Int((TemplateProgression.defaultTolerance * 100).rounded())
        return "\(runs) of this workout with similar settings: every setting within \(percent) % of this one. The pace is "
            + "grade-adjusted, and both figures cover the whole run, so a hilly run can be compared with a flat one."
    }

    /// The pace graph's title, with its unit, as the axis shows only the figures ("Grade-Adjusted Pace (/km)").
    var paceTitle: String {
        "Grade-Adjusted Pace" + (measure.map { " (\($0.unitText))" } ?? "")
    }

    /// The power graph's title, with its unit.
    let powerTitle = "Average Power (W)"

    /// What VoiceOver says for the pace graph: how many runs, the first and the latest.
    var paceSummary: String? {
        guard let measure, let first = pace.first, let last = pace.last else { return nil }
        func spoken(_ point: Point) -> String { measure.text(measure.value(secondsPerKilometer: point.value)) }
        return "Grade-adjusted pace, \(pace.count) runs. First \(spoken(first)), latest \(spoken(last))."
            + (pace.first(where: \.isThisRun).map { " This run \(spoken($0))." } ?? "")
    }

    /// What VoiceOver says for the power graph: how many runs, the first and the latest.
    var powerSummary: String? {
        guard let first = power.first, let last = power.last else { return nil }
        return "Average power, \(power.count) runs. First \(Int(first.value.rounded())) watts, latest \(Int(last.value.rounded())) watts."
            + (power.first(where: \.isThisRun).map { " This run \(Int($0.value.rounded())) watts." } ?? "")
    }
}
