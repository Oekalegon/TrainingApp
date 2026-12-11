import TrainingCore

extension ShoeKind {
    /// The kind's name on the Shoes screens (IOS-145).
    var displayName: String {
        switch self {
        case .road: "Road"
        case .track: "Track"
        case .trail: "Trail"
        case .indoor: "Treadmill and Indoor"
        }
    }
}
