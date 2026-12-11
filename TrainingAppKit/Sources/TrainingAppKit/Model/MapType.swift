import MapStyle

/// How the maps look (IOS-149): the colours of the map's elements, chosen in the activity's edit sheet and used by every map.
///
/// The raw value is what is saved, so a case keeps its raw value when it is renamed.
public enum MapType: String, CaseIterable, Identifiable, Sendable {
    /// The light map.
    case standard
    /// A dark map, for the evening.
    case dark
    /// A pale map for a winter landscape.
    case winter

    /// The key the choice is saved under (`@AppStorage`).
    public static let storageKey = "mapType"

    public var id: String { rawValue }

    /// What the picker calls it.
    public var title: String {
        switch self {
        case .standard: "Standard"
        case .dark: "Dark"
        case .winter: "Winter"
        }
    }

    /// The kit's style for it.
    var style: MapStyle {
        switch self {
        case .standard: .standard
        case .dark: .dark
        case .winter: .winter
        }
    }
}
