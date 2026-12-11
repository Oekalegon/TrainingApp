import Foundation
import MapStyle

/// How the maps look (IOS-149): the colours of the map's elements, chosen in the activity's edit sheet and used by every map.
///
/// The raw value is what is saved, so a case keeps its raw value when it is renamed.
public enum MapType: String, CaseIterable, Identifiable, Sendable {
    /// Dark where it was dark when the activity started, between sunset and sunrise, and standard otherwise. What a
    /// map has until the athlete chooses another.
    case automatic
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
        case .automatic: "Automatic"
        case .standard: "Standard"
        case .dark: "Dark"
        case .winter: "Winter"
        }
    }

    /// The type that is drawn: ``automatic`` is dark at night and standard by day; the others are what they are.
    ///
    /// - Parameter isNight: Whether it was between sunset and sunrise (see ``Daylight``) for what the map shows.
    func resolved(isNight: Bool) -> MapType {
        self == .automatic ? (isNight ? .dark : .standard) : self
    }

    /// Whether it is dark now, for a map that isn't of an activity (the Map tab): by the clock, from 19:00 to 7:00. The
    /// caller passes the date, so that a test can pin it.
    static func isNight(at now: Date, timeZone: TimeZone = .autoupdatingCurrent) -> Bool {
        Daylight.isNight(at: now, bounds: nil, timeZone: timeZone)
    }

    /// The kit's style for it, with ``automatic`` resolved: asking for the style takes the answer to "was it dark?", so no caller
    /// can draw an automatic map without it.
    ///
    /// - Parameter isNight: See ``resolved(isNight:)``.
    func style(isNight: Bool) -> MapStyle {
        switch resolved(isNight: isNight) {
        case .automatic, .standard: .standard
        case .dark: .dark
        case .winter: .winter
        }
    }
}
