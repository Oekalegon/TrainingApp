import Foundation

/// What building maps on the phone left behind. The phone no longer builds maps (MVP4-105): it was too slow. A map built before
/// stays in the library until it is deleted, and its files with it.
enum BuiltMaps {
    /// The folder in the app's own storage for everything about maps that were built on the phone.
    static var root: URL { URL.applicationSupportDirectory.appendingPathComponent("Maps", isDirectory: true) }

    /// Where the maps built on the phone are kept, a folder for each. Deleting such a map deletes its folder
    /// (`MapLibrary.delete(_:deletingFilesIn:)`).
    static var directory: URL { root.appendingPathComponent("Built", isDirectory: true) }

    /// Deletes the region files a build downloaded and didn't remove (one that failed or was cancelled kept them for another try),
    /// which can be hundreds of megabytes that nothing reads any more.
    ///
    /// - Parameter root: ``root``; another folder in tests.
    static func removeLeftoverDownloads(in root: URL = BuiltMaps.root) {
        try? FileManager.default.removeItem(at: root.appendingPathComponent("Sources", isDirectory: true))
    }
}
