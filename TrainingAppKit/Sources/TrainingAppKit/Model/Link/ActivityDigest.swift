import CryptoKit
import Foundation
import TrainingCore

/// What tells whether the Mac's copy of a completed workout is still the iPhone's (MAC-103).
struct ActivityDigest: Codable, Equatable, Sendable {
    /// Of what a list shows: sport, venue, start, duration, distance, linked plan.
    let summary: String
    /// Of everything, samples and steps included, but not the best efforts.
    let content: String

    /// - Parameter activity: Hashed without its best efforts: each store works them out again from the samples when it
    ///   writes the activity, and the Mac describes its own copies (MAC-103). A Mac and an iPhone whose builds work
    ///   them out differently would otherwise disagree about every recent workout and send them all at every session.
    init(_ activity: Activity) {
        summary = Self.summary(of: ActivityListItem(activity))
        var hashed = activity
        hashed.bestEfforts = nil
        content = Self.hash(Self.encoded(hashed))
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
