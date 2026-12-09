import FeatureStore
import Foundation
import MapLibrary

/// The map blocks the iPhone fetched from the Mac (MVP4-106): one block set in a folder of the app's own storage,
/// which joins the one map (MVP4-104) through the map library. The manifest lists only the blocks that have arrived.
struct MacMapBlocks: Sendable {
    /// The block files and their `manifest.json`. Its name is the map's name in the library.
    let folder: URL

    static let name = "From Your Mac"

    /// Under ``BuiltMaps/directory``, so that deleting the map deletes its files.
    static var app: MacMapBlocks {
        MacMapBlocks(folder: BuiltMaps.directory.appendingPathComponent(name, isDirectory: true))
    }

    private var manifestURL: URL { folder.appendingPathComponent("manifest.json") }

    /// What has been fetched; `nil` when nothing has, or the manifest can't be read.
    func manifest() -> StoreManifest? {
        guard let data = try? Data(contentsOf: manifestURL) else { return nil }
        return try? StoreManifest(json: data)
    }

    /// The blocks of the Mac's set that are not here, or that the Mac has built again since.
    ///
    /// A set that doesn't hold together (``StoreManifest/validate()``: a file outside the folder, say) offers nothing.
    func missing(from mac: StoreManifest) -> [StoreManifest.Block] {
        guard (try? mac.validate()) != nil else { return [] }
        guard let here = manifest(), Self.fit(here, mac) else { return mac.blocks }
        return mac.blocks.filter { block in
            !here.blocks.contains {
                $0.x == block.x && $0.y == block.y && $0.bytes == block.bytes && $0.builtAt == block.builtAt
                    && FileManager.default.fileExists(atPath: folder.appendingPathComponent($0.file).path)
            }
        }
    }

    /// An empty file to receive a block into, in the same volume as the blocks.
    func incomingFile() throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Fetched again from the Mac when needed, so not worth a place in a backup.
        var excluded = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? excluded.setResourceValues(values)
        let url = folder.appendingPathComponent("incoming.part")
        guard FileManager.default.createFile(atPath: url.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return url
    }

    /// Takes a whole block file into the set. Blocks of an earlier set that can't be shown with this one (built with
    /// another format or block size) are removed first.
    func add(_ block: StoreManifest.Block, from incoming: URL, of mac: StoreManifest) throws {
        var here: StoreManifest
        if let existing = manifest(), Self.fit(existing, mac) {
            here = existing
        } else {
            for old in manifest()?.blocks ?? [] {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent(old.file))
            }
            here = mac
            here.blocks = []
            here.levels = []
        }
        let target = folder.appendingPathComponent(block.file)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: incoming, to: target)
        here.blocks.removeAll { ($0.x == block.x && $0.y == block.y) || $0.file == block.file }
        here.blocks.append(block)
        try here.jsonData().write(to: manifestURL, options: .atomic)
    }

    /// Puts the set among the maps of the library, or opens it anew there: the library notices a change only by the
    /// entry's own date. The entry is made again each time, which also mends a link broken by an app update that moved
    /// the app's container. The Mac shows the blocks it built the same way (MVP4-107, part b).
    @MainActor
    func show(in library: MapLibrary) {
        guard manifest() != nil else { return }
        if let old = library.maps.first(where: { $0.name == folder.lastPathComponent && $0.kind == .blocks }) {
            try? library.delete(old)
        }
        library.add([folder])
    }

    /// Whether blocks of the two sets can be read as one.
    private static func fit(_ a: StoreManifest, _ b: StoreManifest) -> Bool {
        a.formatVersion == b.formatVersion && a.classifierVersion == b.classifierVersion
            && a.storageZoom == b.storageZoom && a.blockZoom == b.blockZoom && a.bands == b.bands && a.profile == b.profile
    }
}
