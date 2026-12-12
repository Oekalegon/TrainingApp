import Foundation
import TrainingCore

/// How the iPhone and the Mac bring their courses together (MAC-108, link version 5). Courses are local-only on both,
/// never in iCloud; each check of the Mac compares the two lists, and the later change of a course wins, a deletion
/// included.
enum CourseSync {
    /// What one side has: the last change of each course, and when each deleted one was deleted.
    struct Manifest: Codable, Sendable, Equatable {
        var modified: [UUID: Date] = [:]
        var deleted: [UUID: Date] = [:]

        /// The manifest of `store`'s courses and deletions.
        static func of(_ store: any CourseStore) async throws -> Manifest {
            var manifest = Manifest()
            for summary in try await store.courseSummaries() { manifest.modified[summary.id] = summary.modifiedAt }
            for deletion in try await store.courseDeletions() { manifest.deleted[deletion.id] = deletion.deletedAt }
            return manifest
        }
    }

    /// What the iPhone does about the two lists.
    struct Plan: Equatable, Sendable {
        /// Courses to send to the Mac: newer here, or not there.
        var send: [UUID] = []
        /// Courses to fetch from the Mac: newer there, or not here.
        var fetch: [UUID] = []
        /// Deletions to pass on to the Mac.
        var deleteThere: [CourseDeletion] = []
        /// Deletions the Mac passes on, to make here.
        var deleteHere: [CourseDeletion] = []

        var isEmpty: Bool { send.isEmpty && fetch.isEmpty && deleteThere.isEmpty && deleteHere.isEmpty }
    }

    /// Changes this close together are the same change: a date can lose a little on its way through JSON and a store.
    static let sameChange: TimeInterval = 0.001

    /// Compares the iPhone's courses (`here`) with the Mac's (`there`). The later change wins: a course changed after it
    /// was deleted on the other side comes back; a deletion after the last change takes it away. A deletion the other
    /// side doesn't know of is passed on, so it sticks there too.
    static func plan(here: Manifest, there: Manifest) -> Plan {
        var plan = Plan()
        let ids = Set(here.modified.keys).union(here.deleted.keys).union(there.modified.keys).union(there.deleted.keys)
        // In id order, so that a plan reads the same each time.
        for id in ids.sorted(by: { $0.uuidString < $1.uuidString }) {
            switch (here.modified[id], here.deleted[id], there.modified[id], there.deleted[id]) {
            case (let mine?, _, let theirs?, _):
                if mine.timeIntervalSince(theirs) > sameChange { plan.send.append(id) }
                if theirs.timeIntervalSince(mine) > sameChange { plan.fetch.append(id) }
            case (let mine?, _, nil, let deleted?):
                if deleted.timeIntervalSince(mine) > -sameChange {
                    plan.deleteHere.append(CourseDeletion(id: id, deletedAt: deleted))
                } else {
                    plan.send.append(id)
                }
            case (nil, let deleted?, let theirs?, _):
                if deleted.timeIntervalSince(theirs) > -sameChange {
                    plan.deleteThere.append(CourseDeletion(id: id, deletedAt: deleted))
                } else {
                    plan.fetch.append(id)
                }
            case (_?, _, nil, nil):
                plan.send.append(id)
            case (nil, nil, _?, _):
                plan.fetch.append(id)
            case (nil, let deleted?, nil, nil):
                plan.deleteThere.append(CourseDeletion(id: id, deletedAt: deleted))
            case (nil, nil, nil, let deleted?):
                plan.deleteHere.append(CourseDeletion(id: id, deletedAt: deleted))
            case (nil, _?, nil, _?), (nil, nil, nil, nil):
                break
            }
        }
        return plan
    }

    /// Courses per message: a course of a marathon has some thousands of points.
    static let batchSize = 4
}
