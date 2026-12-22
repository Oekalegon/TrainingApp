import Foundation
import TrainingCore

/// What the Mac keeps about what the iPhone sent (MAC-103): the digest of every workout received, so a
/// broken transfer goes on where it stopped, and the athlete's profile.
///
/// The profile is a file of its own, not saved through the store: the store would also write the synced
/// preferences. Neither file is backed up.
actor LinkInbox {
    private let directory: URL
    private var ledger: [UUID: ActivityDigest]?

    init(directory: URL) {
        self.directory = directory
    }

    /// The inbox in the app's Application Support folder.
    static func app() -> LinkInbox {
        LinkInbox(directory: URL.applicationSupportDirectory.appending(path: "Link", directoryHint: .isDirectory))
    }

    private var ledgerURL: URL { directory.appending(path: "received.json") }
    private var profileURL: URL { directory.appending(path: "athlete.json") }

    /// The workouts received, by id.
    func received() -> [UUID: ActivityDigest] {
        if let ledger { return ledger }
        // An unreadable ledger means everything is sent again.
        let read = (try? JSONDecoder().decode([UUID: ActivityDigest].self, from: Data(contentsOf: ledgerURL))) ?? [:]
        ledger = read
        return read
    }

    func record(_ activities: [LinkedActivity]) throws {
        var updated = received()
        for linked in activities { updated[linked.activity.id] = linked.digest }
        try write(updated)
    }

    func forget(_ ids: [UUID]) throws {
        var updated = received()
        for id in ids { updated[id] = nil }
        try write(updated)
    }

    func profile() -> AthleteProfile? {
        try? JSONDecoder().decode(AthleteProfile.self, from: Data(contentsOf: profileURL))
    }

    private var annotationsURL: URL { directory.appending(path: "annotations.json") }

    /// The joins and dismissed warnings the iPhone sent last (APP-78); empty before it sent any.
    func annotations() -> LinkAnnotations {
        (try? JSONDecoder().decode(LinkAnnotations.self, from: Data(contentsOf: annotationsURL))) ?? LinkAnnotations()
    }

    func save(_ annotations: LinkAnnotations) throws {
        try write(JSONEncoder().encode(annotations), to: annotationsURL)
    }

    func save(_ profile: AthleteProfile) throws {
        try write(JSONEncoder().encode(profile), to: profileURL)
    }

    private func write(_ updated: [UUID: ActivityDigest]) throws {
        try write(JSONEncoder().encode(updated), to: ledgerURL)
        ledger = updated
    }

    private func write(_ data: Data, to url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try data.write(to: url, options: .atomic)
    }
}
