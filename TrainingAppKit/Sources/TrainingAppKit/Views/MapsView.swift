import MapLibrary
import SwiftUI
import UniformTypeIdentifiers

/// More ▸ Maps (MVP4-101): the maps on the phone, which are shown together as one (MVP4-104). A map is a `.gmk` file or a folder
/// of blocks made with GeoMapKit (the kit's demo app builds them on the Mac); add one from Files. A map in the list opens the
/// combined map at its area.
struct MapsView: View {
    let library: MapLibrary
    @State private var isAdding = false
    @State private var errors: [MapLibraryError] = []
    @State private var pendingDelete: MapItem?
    /// The maps that can't be opened, by id, with the reason.
    @State private var broken: [String: String] = [:]

    static let openStreetMapCopyright = URL(string: "https://www.openstreetmap.org/copyright")!

    private static let mapType = UTType(filenameExtension: "gmk") ?? .data

    var body: some View {
        List {
            Section {
                ForEach(library.maps) { map in
                    NavigationLink { MapPreviewView(library: library, map: map) } label: { row(map) }
                        .swipeActions { Button("Delete", role: .destructive) { pendingDelete = map } }
                }
                Button("Add Map", systemImage: "plus") { isAdding = true }
            } header: {
                Text("Maps")
            } footer: {
                Text(library.maps.isEmpty
                    ? "Add a .gmk map file, or a folder of map blocks, from Files. Maps are made with GeoMapKit."
                    : "All maps are shown together. A map you linked stays where it is: deleting it here doesn't delete the original. A map fetched from your Mac or built on this phone is deleted with its files.")
            }
            if !library.maps.isEmpty {
                Section {
                    NavigationLink("Show a GPX Route") { GPXRouteMapScreen(library: library) }
                }
            }
            // The credit the activity sheet's map shows only briefly stays findable here.
            Section {
                Link("OpenStreetMap Copyright and Licence", destination: Self.openStreetMapCopyright)
            } header: {
                Text("Map Data")
            } footer: {
                Text("Map data © OpenStreetMap contributors, available under the Open Database Licence. World overview made with Natural Earth.")
            }
            if !errors.isEmpty {
                Section {
                    ForEach(Array(errors.enumerated()), id: \.offset) { _, error in
                        Text(error.localizedDescription).foregroundStyle(.red)
                    }
                }
            }
        }
        .navigationTitle(MoreRoute.maps.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .fileImporter(isPresented: $isAdding, allowedContentTypes: [Self.mapType, .folder], allowsMultipleSelection: true) { result in
            switch result {
            case .success(let urls): errors = library.add(urls).errors
            case .failure(let error): errors = [.unreadable("The file", error.localizedDescription)]
            }
        }
        .confirmationDialog(
            "Delete this map?", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
            titleVisibility: .visible, presenting: pendingDelete
        ) { map in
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
            Text(Self.detail(map)).font(.caption).foregroundStyle(.secondary)
            if let reason = broken[map.id] { Text(reason).font(.caption).foregroundStyle(.red) }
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
