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
        guard let index, listedClimbs.indices.contains(index) else { return "" }
        return index < climbs.count ? ", climb \(index + 1) highlighted" : ", downhill \(index - climbs.count + 1) highlighted"
    }

    /// "From 3 to 48 m, 120 m climbed".
    func spokenSummary(in system: DistanceSystem) -> String {
        let low = ActivityDetailViewModel.heightText(stats.minMeters, in: system)
        let high = ActivityDetailViewModel.heightText(stats.maxMeters, in: system)
        let gain = ActivityDetailViewModel.heightText(stats.gainMeters, in: system)
        return "From \(low) to \(high), \(gain) climbed"
    }
}
