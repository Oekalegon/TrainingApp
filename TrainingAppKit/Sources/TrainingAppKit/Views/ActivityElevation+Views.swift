import TrainingCore

extension ActivityElevation {
    /// The rows of the table: the climbs, then the descents.
    var listedClimbs: [ActivityClimb] { climbs + descents }

    /// Where the row at `index` of the table lies on the time axis.
    func span(ofClimb index: Int?) -> ClosedRange<Double>? {
        index.flatMap { listedClimbs.indices.contains($0) ? listedClimbs[$0].span : nil }
    }

    /// ", climb 2 highlighted", numbered as its row of the table; empty for no highlight.
    func spokenHighlight(ofClimb index: Int?) -> String {
        ActivityClimb.spokenHighlight(ofRow: index, climbCount: climbs.count, descentCount: descents.count)
    }

    /// "From 3 to 48 m, 120 m climbed".
    func spokenSummary(in system: DistanceSystem) -> String {
        let low = ActivityDetailViewModel.heightText(stats.minMeters, in: system)
        let high = ActivityDetailViewModel.heightText(stats.maxMeters, in: system)
        let gain = ActivityDetailViewModel.heightText(stats.gainMeters, in: system)
        return "From \(low) to \(high), \(gain) climbed"
    }
}

extension ActivityClimb {
    /// ", climb 2 highlighted" for row `index` of a table of `climbCount` climbs then `descentCount` descents, numbered
    /// as the table numbers it; empty for no highlight. A workout's and a course's charts say it alike.
    static func spokenHighlight(ofRow index: Int?, climbCount: Int, descentCount: Int) -> String {
        guard let index, (0..<(climbCount + descentCount)).contains(index) else { return "" }
        return index < climbCount ? ", climb \(index + 1) highlighted" : ", downhill \(index - climbCount + 1) highlighted"
    }

    /// The footer under a climbs table: what counts as a climb or a descent.
    static func tableFooter(in system: DistanceSystem) -> String {
        "Hardest first. Each is at least \(ActivityDetailViewModel.heightText(minimumLength, in: system)) long with \(ActivityDetailViewModel.heightText(minimumHeight, in: system)) of height, on average \(minimumGrade.formatted(.percent)) or steeper up, \(minimumDescentGrade.formatted(.percent)) or steeper down."
    }
}
