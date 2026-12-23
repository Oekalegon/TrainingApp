import MapLibrary
import SwiftUI

/// More ▸ Developer ▸ Maps on This Phone (IOS-113): the maps on the phone, which are shown together as one (MVP4-104). Maps come
/// from the Mac (MVP4-106), so nothing is added here. What stays is a way to delete a map, such as one added from Files or built
/// on the phone by an earlier version, and the GPX viewer. A map in the list opens the combined map at its area.
struct MapsView: View {
    let library: MapLibrary
    @State private var errors: [MapLibraryError] = []
    @State private var pendingDelete: MapItem?
    /// The maps that can't be opened, by id, with the reason.
    @State private var broken: [String: String] = [:]

    static let title = "Maps on This Phone"

    var body: some View {
        List {
            Section {
                ForEach(library.maps) { map in
                    NavigationLink { MapPreviewView(library: library, map: map) } label: { row(map) }
                        // Red by tint, not by role: a destructive button takes the row away before the alert is answered.
                        .swipeActions { Button("Delete") { pendingDelete = map }.tint(.red) }
                }
            } footer: {
                Text(library.maps.isEmpty
                    ? "No maps on this phone. They come from your Mac: see More, under Mac."
                    : "All maps are shown together. A map you linked stays where it is: deleting it here doesn't delete the original. A map fetched from your Mac or built on this phone is deleted with its files.")
            }
            if !library.maps.isEmpty {
                Section {
                    NavigationLink("Show a GPX Route") { GPXRouteMapScreen(library: library) }
                }
            }
            if !errors.isEmpty {
                Section {
                    ForEach(Array(errors.enumerated()), id: \.offset) { _, error in
                        Text(error.localizedDescription).foregroundStyle(.red)
                    }
                }
            }
        }
        .navigationTitle(Self.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        // An alert, not a confirmation dialog: iOS 26 shows that as a popover from the view it is attached to (APP-81).
        .alert(
            "Delete this map?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            presenting: pendingDelete
        ) { map in
            Button("Cancel", role: .cancel) {}
            Button("Delete \(map.name)", role: .destructive) {
                errors = []
                do { try library.delete(map, deletingFilesIn: BuiltMaps.directory) } catch { errors = [.unreadable(map.name, error.localizedDescription)] }
            }
        } message: { map in
            Text(Self.deleteMessage(map))
        }
        .onAppear { library.reload() }
        .task(id: library.allMapsKey) {
            broken = Dictionary(uniqueKeysWithValues: library.openAll().failures.map { ($0.id, $0.message) })
        }
    }

    private func row(_ map: MapItem) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(map.name)
            Text(Self.detail(map)).appFont(.caption).foregroundStyle(.secondary)
            if let reason = broken[map.id] { Text(reason).appFont(.caption).foregroundStyle(.red) }
        }
        .accessibilityElement(children: .combine)
    }

    /// What deleting a map does: a copy and a map built on the phone are deleted with their files, a linked folder or file only loses its link.
    static func deleteMessage(_ map: MapItem) -> String {
        switch map.kind {
        case .file: "The copy in the app is deleted."
        case .blocks: "A map fetched from your Mac or built on this phone is deleted with its files; maps from your Mac are fetched again. If you linked a folder, only the link is removed and the original stays where it is."
        case .linkedFile: "Only the link is removed. The file stays where it is."
        }
    }

    /// "42 MB", "Folder of blocks" or "Linked file".
    static func detail(_ map: MapItem) -> String {
        switch map.kind {
        case .file: map.bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? "Map file"
        case .blocks: "Folder of blocks"
        case .linkedFile: "Linked file"
        }
    }
}
