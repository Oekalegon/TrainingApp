import Foundation

/// How far the Mac is in making the height grids of its blocks (IOS-165), for the status bar: the grids made in this
/// run and all it has to make.
struct HeightsProgress: Equatable, Sendable {
    var made: Int
    var total: Int

    /// The share made, from 0 to 1.
    var fraction: Double { total > 0 ? Double(made) / Double(total) : 0 }

    /// What the status bar says: "Making heights for hill shading… 3 of 12 blocks".
    var text: String {
        "Making heights for hill shading… \(made) of \(total) \(total == 1 ? "block" : "blocks")"
    }
}
