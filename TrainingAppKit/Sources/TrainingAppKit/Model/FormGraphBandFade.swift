/// How an outer zone's band fades away from the other zones: heights in the plot, from 0 at its top to 1 at its
/// bottom, as a gradient's points are given.
struct FormGraphBandFade: Equatable, Sendable {
    /// Where the band has its full colour; it keeps it on the side of the other zones.
    let solid: Double
    /// Where nothing of it is left: the plot's bottom for Risk, its top for Detraining.
    let clear: Double
}
