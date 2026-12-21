import Foundation
import TrainingCore

/// The progression of a done activity's template as the activity screen's planned workout card draws it (IOS-134): a
/// point for each time the athlete did the template with similar settings, in grade-adjusted pace, over the date it was
/// done, with a moving average through them.
///
/// The figures come from the kit's ``TemplateProgression``, which does the matching (same template, every parameter within
/// 20 %). The graph needs at least two points to be a progression; with fewer there is no chart at all
/// (``init(progression:thisActivityID:measure:)`` returns `nil`). The activity being shown is marked.
struct TemplateProgressCharts: Equatable {
    /// One run of the template.
    struct Point: Identifiable, Equatable {
        /// The activity's id.
        let id: UUID
        /// When the run was done.
        let date: Date
        /// The value as plotted: faster is higher, so a pace in seconds is negated as the other pace graphs do.
        let value: Double
        /// Whether this is the activity being shown.
        let isThisRun: Bool
    }

    /// The fewest points the graph needs.
    static let minimumPoints = 2

    /// How many runs on each side the moving average takes in (a window of three runs).
    static let averageReach = 1

    /// From this many runs on the moving average takes in one more run on each side (a window of five), to smooth a long
    /// history.
    static let longHistory = 10

    /// The share of the graph's width, from its left edge, where a label has no room to its left.
    static let leftMargin = 0.2

    /// One sample of the moving average.
    struct CurvePoint: Identifiable, Equatable {
        /// The sample's position along the curve.
        let id: Int
        let date: Date
        /// The averaged value, plotted as the points are.
        let value: Double
    }

    /// The grade-adjusted pace of each run as plotted, oldest first.
    let pace: [Point]
    /// How the pace is written, for the workout's sport.
    let measure: ActivityPaceMeasure
    /// How many runs the progression found, whichever figures they have.
    let runCount: Int

    /// The chart of `progression`, or `nil` when fewer than two runs have a grade-adjusted pace or the sport has no pace.
    ///
    /// - Parameters:
    ///   - progression: The runs of the template, from `TrainingModel.templateProgression(for:)`.
    ///   - thisActivityID: The activity being shown, to mark.
    ///   - measure: How to write the pace; `nil` for a sport without a pace, which leaves no chart.
    init?(progression: TemplateProgression, thisActivityID: UUID?, measure: ActivityPaceMeasure?) {
        guard let measure else { return nil }
        let found = progression.entries.compactMap { entry in
            entry.gradeAdjustedSecondsPerKilometer.map {
                Point(
                    id: entry.activityID, date: entry.date,
                    value: measure.plotted(measure.value(secondsPerKilometer: $0)), isThisRun: entry.activityID == thisActivityID)
            }
        }
        guard found.count >= Self.minimumPoints else { return nil }
        self.pace = found
        self.measure = measure
        self.runCount = progression.entries.count
    }

    /// What the card says when a workout made from a template has no graph: how many earlier runs were found and why that is
    /// not enough, so a missing graph can be told from a missing run. Only runs linked to a plan can be found, which the
    /// line says, since a run imported without a plan has no template. The run being shown is one of them when it has
    /// altitude, so none found means it has none.
    ///
    /// - Parameter progression: What the kit found for the workout.
    static func hint(for progression: TemplateProgression) -> String {
        let percent = Int((TemplateProgression.defaultTolerance * 100).rounded())
        switch progression.entries.count {
        case 0:
            return "No run of this workout with similar settings (every setting within \(percent) %) has altitude data. "
                + "Only runs done as a plan count."
        case 1:
            return "1 earlier run of this workout with similar settings found. The graph starts at \(minimumPoints) runs."
        case let count:
            return "\(count) earlier runs found, but not \(minimumPoints) with altitude, which the grade-adjusted pace needs."
        }
    }

    /// The graph's title, with its unit, as the points' labels show only the figures ("Grade-Adjusted Pace (/km)").
    var title: String { "Grade-Adjusted Pace (\(measure.unitText))" }

    /// What the label next to a point says: the pace as the athlete reads it, without a unit.
    func label(for point: Point) -> String { measure.figureText(-point.value) }

    /// Whether a point's label goes on its left: when the point is far enough from the graph's left edge for the text to fit
    /// there; the first points of the graph have theirs on the right.
    func labelIsLeading(_ point: Point) -> Bool {
        guard let first = pace.first?.date, let last = pace.last?.date, last > first else { return false }
        return point.date.timeIntervalSince(first) / last.timeIntervalSince(first) >= Self.leftMargin
    }

    /// The moving average of the pace along the runs, one sample at each run's date, oldest first: each is the mean of the
    /// run and its neighbours on both sides (``averageReach`` of them, or fewer near the ends, so the first and last runs
    /// keep their own value). With fewer than three runs there is nothing to average and the curve passes through the
    /// points. Empty when all runs are on one date.
    var curve: [CurvePoint] {
        guard let first = pace.first?.date, let last = pace.last?.date, last > first else { return [] }
        let reach = pace.count >= Self.longHistory ? Self.averageReach + 1 : Self.averageReach
        return pace.indices.map { index in
            let half = min(reach, index, pace.count - 1 - index)
            let window = pace[(index - half)...(index + half)]
            return CurvePoint(id: index, date: pace[index].date, value: window.reduce(0) { $0 + $1.value } / Double(window.count))
        }
    }

    /// The runs whose pace is written beside them: the slowest, the fastest and the one shown. The labels of the rest would
    /// crowd a graph with many runs, and the curve and the points say the rest.
    var labeledIDs: Set<UUID> {
        var ids = Set(pace.filter(\.isThisRun).map(\.id))
        if let fastest = pace.max(by: { $0.value < $1.value }) { ids.insert(fastest.id) }
        if let slowest = pace.min(by: { $0.value < $1.value }) { ids.insert(slowest.id) }
        return ids
    }

    /// What VoiceOver says for the graph: how many runs, the first, the latest and the one shown.
    var summary: String {
        func spoken(_ point: Point) -> String { measure.text(-point.value) }
        guard let first = pace.first, let last = pace.last else { return "" }
        return "Grade-adjusted pace, \(pace.count) runs. First \(spoken(first)), latest \(spoken(last))."
            + (pace.first(where: \.isThisRun).map { " This run \(spoken($0))." } ?? "")
    }
}
