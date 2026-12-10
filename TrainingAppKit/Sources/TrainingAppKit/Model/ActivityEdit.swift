import TrainingCore

/// What the Edit screen of an activity changes (IOS-119).
public struct ActivityEdit: Equatable, Sendable {
    public var sport: Sport
    public var venue: Venue?
    /// The athlete's name for the activity; empty for none, so it is named after its plan or sport.
    public var title: String
    /// How hard it felt, 1...10; `nil` when not entered.
    public var perceivedExertion: Int?
    public var notes: String

    /// The values `activity` has now.
    public init(_ activity: Activity) {
        sport = activity.sport
        venue = activity.venue
        title = activity.title ?? ""
        perceivedExertion = activity.perceivedExertion
        notes = activity.notes ?? ""
    }

    /// Changes the sport; a venue the new sport doesn't have is dropped.
    public mutating func select(_ sport: Sport) {
        guard sport != self.sport else { return }
        self.sport = sport
        if let venue, !Venue.choices(for: sport).contains(venue) { self.venue = nil }
    }
}
