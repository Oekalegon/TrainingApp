import CoreLocation

/// What the athlete allowed for their position (MVP4-101), apart from the system's authorization values so the choice is tested
/// without a location manager.
enum LocationAccess: Equatable {
    /// Not asked yet.
    case undecided
    /// The athlete said no, or the device doesn't allow it.
    case denied
    /// Allowed, always or when the app is in use.
    case allowed

    init(_ status: CLAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .undecided
        case .denied, .restricted: self = .denied
        default: self = .allowed
        }
    }
}
