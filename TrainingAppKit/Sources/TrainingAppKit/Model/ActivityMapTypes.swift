import Foundation
import Observation

/// The map type the athlete chose for each activity (IOS-149).
///
/// The choice is saved with the activity (``Activity/mapType``), which goes to the Mac with it, so the Mac draws the maps
/// the same way. Completed workouts are changed on the iPhone only, so only the iPhone saves a choice: it keeps it on the
/// device as well, so that a choice shows at once, before the activity is read again. An activity without a choice has
/// ``MapType/automatic``.
///
/// Before the choice was saved with the activity it was kept on the device alone; ``moveChoicesToActivities(_:)``
/// saves those once.
///
/// Read and written from the main thread only (the views and the edit sheet), which is why it is `@unchecked Sendable`: the
/// environment's default value needs a type that can be shared.
@Observable
public final class ActivityMapTypes: @unchecked Sendable {
    /// The one the app uses, saved in the standard defaults.
    public static let shared = ActivityMapTypes(defaults: .standard)

    /// The key the choices on this device are saved under: activity id (a string) to ``MapType/rawValue``.
    public static let storageKey = "activityMapTypes"
    /// Set once the choices kept on this device have been saved with their activities.
    static let movedKey = "activityMapTypesMoved"

    @ObservationIgnored private let defaults: UserDefaults
    private var chosen: [String: String]
    /// Saves a choice with its activity; `nil` where activities aren't changed (the Mac). Set by the app.
    @ObservationIgnored public var save: (@MainActor (UUID, MapType) -> Void)?

    /// - Parameter defaults: Where the choices are saved; a test passes a suite of its own.
    public init(defaults: UserDefaults) {
        self.defaults = defaults
        chosen = defaults.dictionary(forKey: Self.storageKey) as? [String: String] ?? [:]
    }

    /// What the activity's maps look like: the choice made on this device, else the one saved with the activity, else
    /// ``MapType/automatic``. A value that is no longer a type counts as none.
    ///
    /// - Parameter saved: The activity's ``Activity/mapType``.
    public func type(for activityID: UUID, saved: String? = nil) -> MapType {
        (chosen[activityID.uuidString] ?? saved).flatMap(MapType.init(rawValue:)) ?? .automatic
    }

    /// Chooses the look for one activity, and saves it with the activity; the others are not touched. Automatic is kept
    /// too, so that it wins over a look the activity was read with.
    @MainActor
    public func set(_ type: MapType, for activityID: UUID) {
        chosen[activityID.uuidString] = type.rawValue
        defaults.set(chosen, forKey: Self.storageKey)
        save?(activityID, type)
    }

    /// Forgets the choice for an activity that is gone.
    public func forget(_ activityID: UUID) {
        chosen[activityID.uuidString] = nil
        defaults.set(chosen, forKey: Self.storageKey)
    }

    /// Notes that a choice couldn't be saved with its activity, so that the next
    /// ``moveChoicesToActivities(_:)`` saves the choices again: a choice is kept on this device first, and without this
    /// the Mac would never get it.
    public func needsSavingAgain() {
        defaults.set(false, forKey: Self.movedKey)
    }

    /// Saves the choices kept on this device with their activities, once: from then on the activity has them.
    ///
    /// - Parameter save: Saves one; `false` when it couldn't, and all are tried again next time.
    @MainActor
    public func moveChoicesToActivities(_ save: (UUID, MapType) async -> Bool) async {
        guard !defaults.bool(forKey: Self.movedKey) else { return }
        var allSaved = true
        for (key, raw) in chosen {
            guard let id = UUID(uuidString: key), let type = MapType(rawValue: raw) else { continue }
            if await !save(id, type) { allSaved = false }
        }
        if allSaved { defaults.set(true, forKey: Self.movedKey) }
    }
}
