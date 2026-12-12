import CryptoKit
import Foundation
import TrainingCore

/// What tells whether the Mac's copy of a completed workout is still the iPhone's (MAC-103).
struct ActivityDigest: Codable, Equatable, Sendable {
    /// Of what a list shows: sport, venue, start, duration, distance, linked plan.
    let summary: String
    /// Of everything, samples and steps included.
    let content: String

    init(_ activity: Activity) {
        summary = Self.summary(of: ActivityListItem(activity))
        content = Self.hash(Self.encoded(activity))
    }

    init(summary: String, content: String) {
        self.summary = summary
        self.content = content
    }

    static func summary(of item: ActivityListItem) -> String {
        hash(encoded(Summary(
            id: item.id, sport: item.sport, venue: item.venue, start: item.start, duration: item.duration,
            distanceMeters: item.distanceMeters, linkedPlanID: item.linkedPlanID, isCalendarImport: item.isCalendarImport
        )))
    }

    private struct Summary: Encodable {
        let id: UUID
        let sport: Sport
        let venue: Venue?
        let start: Date
        let duration: TimeInterval
        let distanceMeters: Double?
        let linkedPlanID: UUID?
        let isCalendarImport: Bool
    }

    private static func encoded(_ value: some Encodable) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "inf", negativeInfinity: "-inf", nan: "nan")
        return (try? encoder.encode(value)) ?? Data()
    }

    private static func hash(_ data: Data) -> String {
        Data(SHA256.hash(data: data)).base64EncodedString()
    }
}
