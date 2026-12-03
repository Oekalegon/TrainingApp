import GeoCore
import MapDownload
import MapLibrary
import MapUI
import SwiftUI

/// The Map tab (MVP4-101): the athlete's selected map across the whole screen, under the status bar and the tab bar, with the athlete's
/// position highlighted and a button that centres on it. The world overview is under the map, and is shown alone without one
/// (MVP4-103). The athlete can frame an area to download a map for (MVP4-102).
struct MapTabView: View {
    let library: MapLibrary
    @State private var location = LocationModel()
    @State private var opened: OpenedMap?
    @State private var errorText: String?
    @State private var center = Coordinate(latitude: 20, longitude: 0)
    @State private var zoom = 2.0
    @State private var bearing = 0.0
    /// The first position found moves the map to it, once; after that the athlete moves it.
    @State private var centresOnFirstFix = true
    /// The size of the map, for fitting a whole map into it (it spans the screen, so it is known once the view is on screen).
    @State private var viewSize = CGSize(width: 400, height: 800)
    /// The sheet that is open: the list of maps, or the download of one. One `sheet` for both, as SwiftUI only reliably supports one
    /// sheet on a view at a time.
    @State private var sheet: Sheet?
    @State private var isShowingLocationOff = false
    /// Whether the athlete is framing an area to download, and the naming of an area before its download opens.
    @State private var picker = MapAreaPicker()
    /// The height at the bottom of the map that the selection panel and the tab bar cover.
    @State private var bottomRoom = AreaSelection.defaultBottomRoom
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase

    private enum Sheet: Identifiable {
        case maps
        case download(MapDownloadRequest)

        var id: String {
            switch self {
            case .maps: "maps"
            case .download(let request): "download-\(request.id)"
            }
        }
    }

    var body: some View {
        ZStack {
            mapLayer.ignoresSafeArea()
            if picker.isSelecting { areaFrame }
            // Left out, not hidden, while the empty state shows: it has its own buttons, and a hidden one would still be tapped and
            // read out by VoiceOver.
            if (opened != nil || errorText != nil || WorldOverview.source != nil) && !picker.isSelecting { controls }
        }
        .safeAreaInset(edge: .bottom) { if picker.isSelecting { selectionPanel } }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .maps:
                NavigationStack {
                    MapsView(library: library)
                        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { self.sheet = nil } } }
                }
            case .download(let request):
                MapDownloadSheet(model: request.model, area: request.area)
            }
        }
        .alert("Location Is Off", isPresented: $isShowingLocationOff) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Allow TrainingApp to use your location in Settings to see where you are on the map.")
        }
        .task(id: library.selectedMapID) { open() }
        .onAppear { location.start() }
        .onDisappear { location.stop() }
        // A map that fails to open takes the map's place, so there is nothing left to frame.
        .onChange(of: errorText) { _, error in if error != nil { picker.cancel() } }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { location.start() } else { location.stop() }
        }
        .onChange(of: location.coordinate) { _, found in
            guard centresOnFirstFix, let found,
                let view = opened == nil
                    ? MapTabPlan.viewOnFirstFixWithoutMap(found: found, zoom: zoom)
                    : MapTabPlan.viewOnFirstFix(found: found, mapBounds: opened?.bounds, zoom: zoom)
            else { return }
            centresOnFirstFix = false
            center = view.center
            zoom = view.zoom
        }
    }

    @ViewBuilder
    private var mapLayer: some View {
        GeometryReader { proxy in
            Color.clear.onChange(of: proxy.size, initial: true) { _, size in viewSize = size }
            if errorText == nil, let source = WorldOverview.display(over: opened?.source) {
                ZStack {
                    // The map the athlete added with the world overview under it; the overview alone while there is no map.
                    MapView(source: source, center: $center, zoom: $zoom, bearing: $bearing)
                        .id(opened?.id ?? "world-overview")
                        .accessibilityLabel("Map")
                        .accessibilityHint("Pan and pinch to look around.")
                    if let coordinate = location.coordinate {
                        UserLocationDotView(
                            coordinate: coordinate, accuracy: location.accuracy, center: center, zoom: zoom, bearing: bearing,
                            size: proxy.size)
                    }
                }
            } else if let errorText {
                ContentUnavailableView {
                    Label("Map Not Available", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(errorText)
                } actions: {
                    Button("Maps") { sheet = .maps }
                }
            } else {
                ContentUnavailableView {
                    Label("No Map", systemImage: "map")
                } description: {
                    Text("Add a map to see where you are and where your routes go.")
                } actions: {
                    if location.coordinate != nil {
                        Button("Download a Map for Here") { downloadMapHere() }.disabled(picker.isNaming)
                    }
                    Button("Add a Map") { sheet = .maps }
                }
            }
        }
        .background(.background)
    }

    /// The frame on the map view, above the selection panel.
    private var selectionFrame: CGRect { AreaSelection.frame(in: viewSize, bottomRoom: bottomRoom) }

    /// What is inside the frame now, from the map's position and zoom.
    private var selection: AreaSelection? {
        AreaSelection(center: center, zoom: zoom, bearing: bearing, viewSize: viewSize, frame: selectionFrame)
    }

    /// The frame the athlete moves the map under: the map outside it is dimmed, and touches pass through to the map.
    private var areaFrame: some View {
        let frame = selectionFrame
        return ZStack {
            Rectangle().fill(.black.opacity(0.35))
                .mask(Rectangle().overlay(Rectangle().path(in: frame).fill(.black).blendMode(.destinationOut)).compositingGroup())
            RoundedRectangle(cornerRadius: 6).stroke(.white, style: StrokeStyle(lineWidth: 2, dash: [8, 5])).frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Says how big the selection is and offers to download it or leave. It carries the map's credit, which it covers on the map.
    private var selectionPanel: some View {
        let selection = selection
        // Side by side, the buttons' titles break into a tall column at the accessibility text sizes.
        let buttons = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))
        return VStack(spacing: 10) {
            if let selection {
                Text(selection.sizeText()).font(.headline)
                Text(selection.fitsPhone
                    ? "Move and zoom the map to frame the area you want."
                    : "Too big to build on the phone: zoom in until the area is at most \(Int(MapArea.maximumSideKilometres)) km across.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            } else {
                Text("Move or zoom the map to select an area.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            buttons {
                Button("Cancel", role: .cancel) { picker.cancel() }.buttonStyle(.bordered)
                Button { downloadSelection() } label: {
                    if picker.isNaming {
                        ProgressView().accessibilityLabel("Preparing the download")
                    } else {
                        Label("Download This Area", systemImage: "arrow.down.circle")
                    }
                }
                .buttonStyle(.borderedProminent)
                .disabled(selection?.fitsPhone != true || picker.isNaming)
            }
            .controlSize(.large)
            if let credit = WorldOverview.display(over: opened?.source)?.attribution {
                Text(credit).font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
            }
        }
        .padding()
        .frame(maxWidth: .infinity)
        .background(.regularMaterial)
        // The map spans the screen, so its coordinates are the global ones: the frame ends a little above the panel.
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { top in
            bottomRoom = max(viewSize.height - top + 12, 0)
        }
    }

    /// Opens the download of the framed area, named after the place in its middle.
    private func downloadSelection() {
        guard let selection else { return }
        picker.prepare(near: selection.center, area: { selection.area(named: $0) }, open: openDownload)
    }

    private func openDownload(_ area: MapArea) {
        sheet = .download(MapDownloadRequest(area: area, model: MapDownloadModel.live(library: library)))
    }

    /// The buttons over the map, in the safe area so the status bar and the tab bar don't cover them.
    private var controls: some View {
        VStack(spacing: 12) {
            Button { centreOnMe() } label: {
                Image(systemName: location.denied ? "location.slash" : (location.isFollowing && location.coordinate != nil ? "location.fill" : "location"))
                    .frame(width: 24, height: 24)
            }
            .accessibilityLabel("Centre on my location")
            Button { sheet = .maps } label: {
                Image(systemName: "map").frame(width: 24, height: 24)
            }
            .accessibilityLabel("Maps")
            if MapTabPlan.offersAreaSelection(hasOpenMap: opened != nil, hasError: errorText != nil, hasOverview: WorldOverview.source != nil) {
                Button { startSelecting() } label: {
                    Image(systemName: "rectangle.dashed").frame(width: 24, height: 24)
                }
                .accessibilityLabel("Select an area to download")
            }
            Button { downloadMapHere() } label: {
                if picker.isNaming {
                    ProgressView().frame(width: 24, height: 24)
                } else {
                    Image(systemName: "arrow.down.circle").frame(width: 24, height: 24)
                }
            }
            .disabled(location.coordinate == nil || picker.isNaming)
            .accessibilityLabel("Download a map for here")
        }
        .buttonStyle(.glass)
        .buttonBorderShape(.circle)
        .controlSize(.large)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
        .padding(.horizontal, 12)
        .padding(.top, 8)
    }

    /// Opens the download of the map round the athlete's position.
    private func downloadMapHere() {
        guard let coordinate = location.coordinate else { return }
        picker.prepare(near: coordinate, area: { MapArea.around(coordinate, name: $0) }, open: openDownload)
    }

    private func startSelecting() {
        // A first position that arrives now must not move the map under the frame.
        centresOnFirstFix = false
        picker.startSelecting()
    }

    private func centreOnMe() {
        location.start()
        if let coordinate = location.coordinate {
            centresOnFirstFix = false
            center = coordinate
            zoom = max(zoom, opened == nil ? WorldOverview.positionZoom : MapTabPlan.positionZoom)
        } else if location.denied {
            isShowingLocationOff = true
        } else {
            // The position isn't known yet: the first one found moves the map.
            centresOnFirstFix = true
        }
    }

    /// Opens the selected map and looks at the athlete's position if it is on it, and at the whole map if not.
    private func open() {
        guard let item = library.selectedMap else {
            opened = nil
            errorText = nil
            return
        }
        do {
            let map = try library.open(item)
            opened = map
            errorText = nil
            if let view = MapTabPlan.viewOnOpening(position: location.coordinate, mapBounds: map.bounds, viewSize: viewSize) {
                center = view.center
                zoom = view.zoom
            }
        } catch {
            opened = nil
            errorText = error.localizedDescription
        }
    }
}
