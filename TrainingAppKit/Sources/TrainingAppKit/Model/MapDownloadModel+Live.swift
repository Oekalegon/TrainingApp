import Foundation
import MapDownload
import MapLibrary
import Regions

extension MapDownloadModel {
    /// The folder for everything the app downloads or builds for maps, in the app's own storage.
    private static var mapsRoot: URL { URL.applicationSupportDirectory.appendingPathComponent("Maps", isDirectory: true) }

    /// Where the maps built on the phone are kept, a folder for each. Deleting such a map deletes its folder (`MapLibrary.delete(_:deletingFilesIn:)`).
    static var builtMapsDirectory: URL { mapsRoot.appendingPathComponent("Built", isDirectory: true) }

    /// The address of the ready-made maps' `index.json`: `nil` until a server exists, so maps are built on the phone.
    static let hostedIndexURL: URL? = nil

    /// The model the app uses: a ready-made map from the server when it has one, and a build on the phone when not.
    ///
    /// Maps built on the phone and the region files they are built from are kept in the app's own storage, on the device and out of
    /// backups (they can be made again): a run's map is there without a network. In the simulator, `-mapSourceCache <folder>` reads the
    /// region files from a folder of the Mac (GeoMapKit's own cache, for example), and never deletes them.
    @MainActor
    static func live(library: MapLibrary) -> MapDownloadModel {
        let root = Self.mapsRoot
        let built = Self.builtMapsDirectory
        var sources = root.appendingPathComponent("Sources", isDirectory: true)
        var removesSources = true
        var staleAfter: TimeInterval = 30 * 24 * 3600
        #if targetEnvironment(simulator)
        if let path = UserDefaults.standard.string(forKey: "mapSourceCache"), !path.isEmpty {
            sources = URL(fileURLWithPath: path, isDirectory: true)
            removesSources = false
            staleAfter = .infinity
        }
        #endif
        for folder in [built, sources] {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        excludeFromBackup(built)
        if removesSources { excludeFromBackup(sources) }
        let downloader = URLSessionDownloader(userAgent: "TrainingApp")
        return MapDownloadModel(
            library: library, hosted: URLSessionHostedMapCatalog(indexURL: Self.hostedIndexURL, userAgent: "TrainingApp"),
            phone: GeofabrikPhoneBuilder(
                cacheDirectory: sources, userAgent: "TrainingApp", downloader: downloader, removesSources: removesSources, staleAfter: staleAfter),
            downloader: downloader, builtDirectory: built)
    }

    /// Keeps a folder out of iCloud and device backups: what is in it can be downloaded again.
    private static func excludeFromBackup(_ folder: URL) {
        var folder = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
    }
}
