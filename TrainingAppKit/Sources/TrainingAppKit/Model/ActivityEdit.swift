import Foundation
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
    /// The tags that are on (IOS-120).
    public private(set) var tags: [ActivityTag]
    /// The tags the screen opened with, to tell whether the athlete changed them.
    private let initialTags: [ActivityTag]
    /// The pair of shoes it was done in (IOS-145), or `nil` for none.
    public var shoeID: UUID?
    /// Whether the athlete had chosen tags before.
    private let hadChosenTags: Bool

    /// The tags to store: `nil`, which follows the linked plan, until the athlete changes them.
    var chosenTags: [ActivityTag]? {
        !hadChosenTags && tags == initialTags ? nil : tags
    }

    /// Turns `tag` on, or off when it is on.
    public mutating func toggle(_ tag: ActivityTag) {
        if tags.contains(tag) {
            tags.removeAll { $0 == tag }
        } else {
            add(tag)
        }
    }

    /// Turns `tag` on.
    public mutating func add(_ tag: ActivityTag) {
        tags = ActivityTag.normalized(tags + [tag])
    }

    /// The values `activity` has now.
    ///
    /// - Parameters:
    ///   - activity: The activity to edit.
    ///   - tags: The tags it shows, which may come from its plan; its own choice when `nil`.
    public init(_ activity: Activity, tags: [ActivityTag]? = nil) {
        sport = activity.sport
        shoeID = activity.shoeID
        venue = activity.venue
        title = activity.title ?? ""
        perceivedExertion = activity.perceivedExertion
        notes = activity.notes ?? ""
        self.tags = tags ?? activity.tags ?? []
        initialTags = self.tags
        hadChosenTags = activity.tags != nil
    }

    /// Changes the sport; a venue the new sport doesn't have is dropped, and the shoes for a sport done without.
    public mutating func select(_ sport: Sport) {
        guard sport != self.sport else { return }
        self.sport = sport
        if !ShoeKind.sports.contains(sport) { shoeID = nil }
        if let venue, !Venue.choices(for: sport).contains(venue) { self.venue = nil }
    }
}
