import Foundation
import Observation

/// The map type the athlete chose for each activity (IOS-149), kept on this device.
///
/// The choice is how the athlete wants to see that one activity's maps, not health data, and it is not synced: a type chosen on
/// the iPhone isn't on the Mac. An activity without a choice has ``MapType/automatic``, and choosing it again forgets the entry, so
/// the list only holds what differs from the default.
///
/// Read and written from the main thread only (the views and the edit sheet), which is why it is `@unchecked Sendable`: the
/// environment's default value needs a type that can be shared.
@Observable
public final class ActivityMapTypes: @unchecked Sendable {
    /// The one the app uses, saved in the standard defaults.
    public static let shared = ActivityMapTypes(defaults: .standard)

    /// The key the choices are saved under: activity id (a string) to ``MapType/rawValue``.
    public static let storageKey = "activityMapTypes"

    @ObservationIgnored private let defaults: UserDefaults
    private var chosen: [String: String]

    /// - Parameter defaults: Where the choices are saved; a test passes a suite of its own.
    public init(defaults: UserDefaults) {
        self.defaults = defaults
        chosen = defaults.dictionary(forKey: Self.storageKey) as? [String: String] ?? [:]
    }

    /// What the activity's maps look like: the athlete's choice, else ``MapType/automatic``. A saved value that is no longer a type
    /// counts as none.
    public func type(for activityID: UUID) -> MapType {
        chosen[activityID.uuidString].flatMap(MapType.init(rawValue:)) ?? .automatic
    }

    /// Saves the choice for one activity; the others are not touched.
    public func set(_ type: MapType, for activityID: UUID) {
        if type == .automatic {
            chosen[activityID.uuidString] = nil
        } else {
            chosen[activityID.uuidString] = type.rawValue
        }
        defaults.set(chosen, forKey: Self.storageKey)
    }
}
