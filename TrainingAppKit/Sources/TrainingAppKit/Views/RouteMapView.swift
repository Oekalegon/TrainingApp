import FeatureStore
import GeoCore
import MapLibrary
import MapRender
import MapStyle
import MapUI
import SwiftUI

/// A route drawn over the athlete's maps (MVP4-101, MVP4-104). Where there is no map to show it says why, in words, and not an
/// empty frame: no map yet, the route is outside the maps, or none can be opened. The activity screen asks for the route's
/// line alone instead (``RouteSketchView``, IOS-118).
public struct RouteMapView: View {
    /// Not `@State`: the model is `@Observable` and owned by the caller, and a `@State` copy would keep the first model when the caller
    /// passes another one (a second GPX file) into the same view.
    private let viewModel: RouteMapViewModel
    private let topInset: Double
    private let bottomInset: Double
    private let showsCredit: Bool
    /// Whether a route without a map is drawn on the background alone, rather than with a message why there is no map.
    private let sketchesWithoutMap: Bool
    /// A place marked on the route (IOS-130); `nil` marks none.
    private let marker: Coordinate?
    /// A stretch of the route marked over it (MAC-112), such as a climb picked in a table; empty marks none.
    private let highlight: [Coordinate]
    /// Whether the map moves to the highlighted stretch, and back to the whole route when it is gone (MAC-112).
    private let zoomsToHighlight: Bool
    /// Whether the map can't be panned or zoomed: a picture that only moves to what is picked.
    private let locksGestures: Bool
    /// Whether a map that follows the highlight zooms in on it; else it only marks it, on the whole route.
    private let zoomsIn: Bool
    /// Whether the map writes the names of places, roads and water. A picture in a screen (the activity's header and its
    /// small maps) has none, since nobody can read it there and the route is the point; only the map that is panned and
    /// zoomed has them (IOS-149).
    private let showsLabels: Bool
    /// The look of the map, chosen in the activity's edit sheet.
    @Environment(\.activityMapType) private var mapType
    @Environment(\.mapIsNight) private var isNight

    /// - Parameter showsLabels: `false` for a map that is only a picture.
    public init(viewModel: RouteMapViewModel, showsLabels: Bool = true) {
        self.init(viewModel: viewModel, topInset: 0, bottomInset: 0, showsCredit: true, showsLabels: showsLabels)
    }

    /// - Parameters:
    ///   - topInset: Points at the top the route and the messages stay out of.
    ///   - bottomInset: The same at the bottom.
    ///   - showsCredit: `false` when the caller covers the map's corner and shows the data credit itself.
    ///   - sketchesWithoutMap: Draws the route alone where there is no map, and nothing while the map opens.
    ///   - showsLabels: `false` for a map that is only a picture, which has no names on it.
    init(
        viewModel: RouteMapViewModel, topInset: Double, bottomInset: Double, showsCredit: Bool,
        sketchesWithoutMap: Bool = false, marker: Coordinate? = nil, highlight: [Coordinate] = [], zoomsToHighlight: Bool = false, showsLabels: Bool = true,
        locksGestures: Bool = false, zoomsIn: Bool = true
    ) {
        self.viewModel = viewModel
        self.topInset = topInset
        self.bottomInset = bottomInset
        self.showsCredit = showsCredit
        self.sketchesWithoutMap = sketchesWithoutMap
        self.marker = marker
        self.highlight = highlight
        self.zoomsToHighlight = zoomsToHighlight
        self.showsLabels = showsLabels
        self.locksGestures = locksGestures
        self.zoomsIn = zoomsIn
    }

    /// The style of the route's map: of the athlete's map type, with or without the data credit (the caller shows it itself) and with or
    /// without labels.
    static func style(showsCredit: Bool, showsLabels: Bool, mapType: MapType, isNight: Bool) -> MapStyle {
        var style = mapType.style(isNight: isNight)
        if !showsCredit { style.attribution = .hidden }
        if !showsLabels {
            style.labels = LabelSettings(maximumCount: 0)
            // The borders of parks and reserves are lines without a name on them: they look like paths. A picture keeps the
            // national and state borders only (IOS-149).
            for borderOfProtectedArea in FeatureClass.protectedAreaBorders { style.classes[borderOfProtectedArea] = nil }
        }
        return style
    }

    public var body: some View {
        GeometryReader { geometry in
            content(size: geometry.size)
                .frame(width: geometry.size.width, height: geometry.size.height)
                .task(id: LoadKey(
                    model: ObjectIdentifier(viewModel), size: geometry.size, maps: viewModel.library.allMapsKey,
                    top: topInset, bottom: bottomInset
                )) {
                    viewModel.load(viewSize: geometry.size, topInset: topInset, bottomInset: bottomInset)
                }
        }
    }

    @ViewBuilder
    private func content(size: CGSize) -> some View {
        switch viewModel.state {
        case .idle where sketchesWithoutMap:
            Color.clear
        case .noMap where sketchesWithoutMap, .outsideMaps where sketchesWithoutMap, .failed where sketchesWithoutMap:
            RouteSketchView(
                route: viewModel.route, topInset: topInset, bottomInset: bottomInset, marker: marker, highlight: highlight)
        case .idle:
            ProgressView()
        case .noMap:
            message("No Map", systemImage: "map", text: viewModel.noMapText)
        case .outsideMaps:
            message("Outside Your Maps", systemImage: "map", text: viewModel.outsideMapsText)
        case .failed(let text):
            message("Map Not Available", systemImage: "exclamationmark.triangle", text: text)
        case .ready(let ready):
            RouteMapReadyView(
                ready: ready, showsCredit: showsCredit, showsLabels: showsLabels, mapType: mapType, isNight: isNight, marker: marker,
                highlight: highlight,
                focus: zoomsToHighlight ? RouteMapFocus(size: size, topInset: topInset, bottomInset: bottomInset, zoomsIn: zoomsIn) : nil,
                locksGestures: locksGestures
            ) { center, zoom in
                // A map that follows the highlight opens on the whole route again; where it looks is only noted.
                if zoomsToHighlight {
                    if !locksGestures { viewModel.see(center: center, zoom: zoom) }
                } else {
                    viewModel.keep(center: center, zoom: zoom)
                }
            }
                // A new map (or a new route position) is a new view: the kit reads its source once, when the view is made.
                // The look is part of the view as well: the kit reads the style when it makes the map.
                .id(ready.maps.key + mapType.resolved(isNight: isNight).rawValue)
        }
    }

    /// What the map is loaded for: another model, size or set of maps loads it again.
    private struct LoadKey: Equatable {
        let model: ObjectIdentifier
        let size: CGSize
        let maps: String
        let top: Double
        let bottom: Double
    }

    private func message(_ title: LocalizedStringKey, systemImage: String, text: String) -> some View {
        ContentUnavailableView(title, systemImage: systemImage, description: Text(text))
            .padding(.top, topInset)
            .padding(.bottom, bottomInset)
    }
}

/// The map itself, with the centre and zoom the athlete changes by panning and pinching, starting where the route fits.
private struct RouteMapReadyView: View {
    let ready: RouteMapViewModel.Ready
    let showsCredit: Bool
    let showsLabels: Bool
    let mapType: MapType
    let isNight: Bool
    let marker: Coordinate?
    let highlight: [Coordinate]
    /// Where the map moves to show the highlight; `nil` for a map that stays where it is.
    let focus: RouteMapFocus?
    /// Whether what gestures write is dropped.
    let locksGestures: Bool
    /// Told where the athlete moved the map, so a new map view opens there.
    let onMove: (Coordinate, Double) -> Void
    @State private var center: Coordinate
    @State private var zoom: Double
    /// What the map last moved to show: the highlight, and whether it zoomed in on it.
    @State private var flown = Flown(highlight: [], zoomsIn: true)

    init(
        ready: RouteMapViewModel.Ready, showsCredit: Bool, showsLabels: Bool, mapType: MapType, isNight: Bool, marker: Coordinate?,
        highlight: [Coordinate], focus: RouteMapFocus? = nil, locksGestures: Bool = false,
        onMove: @escaping (Coordinate, Double) -> Void
    ) {
        self.ready = ready
        self.showsCredit = showsCredit
        self.showsLabels = showsLabels
        self.mapType = mapType
        self.isNight = isNight
        self.marker = marker
        self.highlight = highlight
        self.focus = focus
        self.locksGestures = locksGestures
        self.onMove = onMove
        _center = State(initialValue: ready.center)
        _zoom = State(initialValue: ready.zoom)
    }

    var body: some View {
        MapView(
            source: ready.source, style: style,
            // A locked map is moved by the highlight alone: what a drag, a pinch or a scroll writes is dropped.
            // Hit testing can't do this, since the map reads the scroll wheel from the window.
            center: !locksGestures ? $center : Binding(get: { center }, set: { _ in }),
            zoom: !locksGestures ? $zoom : Binding(get: { zoom }, set: { _ in }), bearing: .constant(0), overlays: [mapType.resolved(isNight: isNight) == .dark ? ready.darkOverlay : ready.overlay])
            .appMapTerrain()
            // A view of another size puts the route elsewhere.
            .onChange(of: [ready.center.latitude, ready.center.longitude, ready.zoom]) {
                center = ready.center
                zoom = ready.zoom
            }
            .onChange(of: [center.latitude, center.longitude, zoom]) { onMove(center, zoom) }
            // The picked stretch fills the map, and with nothing picked the whole route does again (MAC-112).
            // Again when the view changes size, so the stretch keeps fitting.
            .task(id: focus.map { FocusKey(focus: $0, highlight: highlight, whole: [ready.center.latitude, ready.center.longitude, ready.zoom]) }) {
                guard let focus else { return }
                let target = (focus.zoomsIn ? focus.view(of: highlight) : nil) ?? (ready.center, ready.zoom)
                let shown = Flown(highlight: highlight, zoomsIn: focus.zoomsIn)
                // Only the size changed, as when the map is scrolled away: it follows at once. Another stretch, or zooming
                // back out because the main map takes over, is flown to.
                if flown == shown {
                    center = target.center
                    zoom = target.zoom
                } else {
                    await fly(to: target.center, zoom: target.zoom)
                    if !Task.isCancelled { flown = shown }
                }
            }
            .accessibilityLabel("Map of the route")
            .accessibilityHint(locksGestures ? "" : "Pan and pinch to look around.")
            // Over the map, not an overlay of it: those are part of the map's cached image, which a moving marker
            // would draw again at every step.
            .overlay {
                if highlight.count > 1 {
                    GeometryReader { geometry in
                        let viewport = MapViewport(
                            center: center, zoom: zoom, width: geometry.size.width, height: geometry.size.height)
                        RouteHighlightLine(points: highlight.map { coordinate in
                            let point = viewport.screenPoint(for: coordinate)
                            return CGPoint(x: point.x, y: point.y)
                        })
                    }
                    .allowsHitTesting(false)
                }
            }
            .overlay {
                if let marker {
                    GeometryReader { geometry in
                        let point = MapViewport(
                            center: center, zoom: zoom, width: geometry.size.width, height: geometry.size.height
                        ).screenPoint(for: marker)
                        RouteMarkerDot().position(x: point.x, y: point.y)
                    }
                    .allowsHitTesting(false)
                }
            }
    }

    private struct Flown: Equatable {
        let highlight: [Coordinate]
        let zoomsIn: Bool
    }

    /// What the map's view of the highlight depends on.
    private struct FocusKey: Equatable {
        let focus: RouteMapFocus
        let highlight: [Coordinate]
        /// Where the whole route shows, which changes a moment after the size does.
        let whole: [Double]
    }

    /// Moves the map to `target` in steps, easing in and out; a new target cancels the task and starts from where it is.
    private func fly(to target: Coordinate, zoom targetZoom: Double) async {
        let start = center, startZoom = zoom
        guard abs(start.latitude - target.latitude) > 1e-9 || abs(start.longitude - target.longitude) > 1e-9
            || abs(startZoom - targetZoom) > 1e-6 else { return }
        let steps = 30
        for step in 1...steps {
            let t = Double(step) / Double(steps)
            let eased = t < 0.5 ? 2 * t * t : 1 - pow(-2 * t + 2, 2) / 2
            // In Web Mercator, so the route moves straight across the view; longitude is already linear in it.
            let y = WebMercator.y(latitude: start.latitude), ty = WebMercator.y(latitude: target.latitude)
            center = Coordinate(
                latitude: WebMercator.latitude(y: y + (ty - y) * eased),
                longitude: start.longitude + (target.longitude - start.longitude) * eased)
            zoom = startZoom + (targetZoom - startZoom) * eased
            guard (try? await Task.sleep(for: .milliseconds(16))) != nil else { return }
        }
    }

    private var style: MapStyle { RouteMapView.style(showsCredit: showsCredit, showsLabels: showsLabels, mapType: mapType, isNight: isNight) }
}

/// How a map that follows the highlighted stretch fits it (MAC-112): the stretch takes the free part of the view, as the
/// whole route does (``RouteMapPlan``).
struct RouteMapFocus: Equatable {
    let size: CGSize
    let topInset: Double
    let bottomInset: Double
    var zoomsIn = true

    /// The centre and zoom that show `stretch`; `nil` for one too short to show.
    func view(of stretch: [Coordinate]) -> (center: Coordinate, zoom: Double)? {
        guard stretch.count > 1, size.width > 0, size.height > 0 else { return nil }
        let latitudes = stretch.map(\.latitude), longitudes = stretch.map(\.longitude)
        let box = BoundingBox(
            south: latitudes.min()!, west: longitudes.min()!, north: latitudes.max()!, east: longitudes.max()!)
        guard case .show(let center, let zoom) = RouteMapPlan.make(
            routeBounds: box, mapBounds: [], viewSize: size, topInset: topInset, bottomInset: bottomInset
        ) else { return nil }
        return (center, zoom)
    }
}

extension FeatureClass {
    /// The borders of national parks, nature reserves and other protected areas, on land and in the sea. National and state borders are
    /// other classes (``countryBorder``, ``boundary``).
    static let protectedAreaBorders: [FeatureClass] = [.parkBorder, .parkBorderSea]
}

/// The marker of a place on a route (IOS-130), on a map or on the line alone.
struct RouteMarkerDot: View {
    var body: some View {
        Circle().fill(.orange).frame(width: 16, height: 16)
            .overlay(Circle().stroke(.white, lineWidth: 3))
            .shadow(color: .black.opacity(0.3), radius: 2)
            .accessibilityElement()
            .accessibilityLabel("Selected position")
    }
}

/// A stretch of a route marked over it (MAC-112): a broad line in the highlight colour with a white edge.
struct RouteHighlightLine: View {
    let points: [CGPoint]

    var body: some View {
        Canvas { context, _ in
            var path = Path()
            path.addLines(points)
            let round = StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round)
            context.stroke(path, with: .color(.white), style: round)
            context.stroke(path, with: .color(.blue), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}
