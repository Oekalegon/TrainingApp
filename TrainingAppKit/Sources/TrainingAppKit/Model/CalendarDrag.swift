import Foundation

/// What is dragged onto a day of the Mac calendar, and how it travels as text.
enum CalendarDrag: Equatable, Sendable {
    /// A planned workout of the calendar, to move or copy.
    case plan(UUID)
    /// A workout of the library, to plan (MAC-104).
    case template(UUID)
    /// A race of the calendar, to move (MAC-105).
    case race(UUID)

    private static let templatePrefix = "template:"
    private static let racePrefix = "race:"

    var text: String {
        switch self {
        case .plan(let id): id.uuidString
        case .template(let id): Self.templatePrefix + id.uuidString
        case .race(let id): Self.racePrefix + id.uuidString
        }
    }

    /// `nil` for text that is none of these, such as something dragged in from another app.
    init?(text: String) {
        if text.hasPrefix(Self.templatePrefix) {
            guard let id = UUID(uuidString: String(text.dropFirst(Self.templatePrefix.count))) else { return nil }
            self = .template(id)
        } else if text.hasPrefix(Self.racePrefix) {
            guard let id = UUID(uuidString: String(text.dropFirst(Self.racePrefix.count))) else { return nil }
            self = .race(id)
        } else {
            guard let id = UUID(uuidString: text) else { return nil }
            self = .plan(id)
        }
    }
}
