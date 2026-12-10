import TrainingCore

/// The on/off buttons the Edit screen offers for an activity's venue (IOS-119): a first row of places, and for a track
/// or a trail a second row that says which kind.
enum VenueButton: Hashable {
    case road, trail, track, treadmill
    /// Indoors without a surface, for a sport that has no treadmill (cycling).
    case indoors

    /// The first row for `sport`, in the order shown; empty for a sport without venues.
    static func row(for sport: Sport) -> [VenueButton] {
        let choices = Venue.choices(for: sport)
        return [VenueButton.road, .trail, .track, .treadmill, .indoors].filter { choices.contains($0.venue) }
    }

    /// The venue a tap on the button sets: a track outdoors and a trail on the trail, until the second row says
    /// otherwise.
    var venue: Venue {
        switch self {
        case .road: .outdoor(.road)
        case .trail: .outdoor(.trail)
        case .track: .outdoor(.track)
        case .treadmill: .indoor(.treadmill)
        case .indoors: .indoor(nil)
        }
    }

    var title: String {
        switch self {
        case .road: "Road"
        case .trail: "Trail"
        case .track: "Track"
        case .treadmill: "Treadmill"
        case .indoors: "Indoor"
        }
    }

    /// Whether `venue` is one of this button's.
    func isOn(for venue: Venue?) -> Bool {
        self == .trail ? venue == .outdoor(.trail) || venue == .outdoor(.offtrail)
            : self == .track ? venue == .outdoor(.track) || venue == .indoor(.track)
            : venue == self.venue
    }

    /// The second row under this button for `sport`: indoor or outdoor for a track, on or off the trail for a trail.
    func variants(for sport: Sport) -> [(title: String, venue: Venue)] {
        let all: [(title: String, venue: Venue)] = switch self {
        case .track: [("Indoor", .indoor(.track)), ("Outdoor", .outdoor(.track))]
        case .trail: [("On-Trail", .outdoor(.trail)), ("Off-Trail", .outdoor(.offtrail))]
        case .road, .treadmill, .indoors: []
        }
        return all.filter { Venue.choices(for: sport).contains($0.venue) }
    }
}
