import MapLibrary
import SwiftUI
import Tracks
import TrainingCore

extension EnvironmentValues {
    /// The source of route maps: set on the iPhone's tabs and the Mac's planning window; `nil` where there are no maps
    /// (previews, tests), and the screen then shows none.
    @Entry var activityRouteSource: ActivityRouteSource?
    /// Whether the activity the maps below show started at night, for the automatic map type (IOS-149).
    @Entry var mapIsNight = false
    /// The map type chosen for the activity the maps below show (IOS-149).
    @Entry var activityMapType = MapType.automatic
    /// Where the athlete's map type choices are kept.
    @Entry var activityMapTypes = ActivityMapTypes.shared
    /// Where the activity screen finds the name of the place an activity started (IOS-118): set on the iPhone's tabs;
    /// `nil` elsewhere, and the screen then names no place.
    @Entry var activityPlaceNames: ActivityPlaceNames?
    /// Where a course's own screen finds the town or city and country it starts in (APP-88); names kept apart from
    /// ``activityPlaceNames``, which are without the country.
    @Entry var courseLocations: ActivityPlaceNames?
    /// The planned workouts' weather forecasts (IOS-169); `nil` where there are none, as in previews and on the Mac.
    @Entry var plannedForecasts: PlannedForecasts?
}

/// What the top of the activity screen shows (IOS-118): the route's map (MVP4-109), or for an activity without a route
/// (treadmill, pool, strength, an indoor ride, a calendar import) the sport's symbol on its workout colour.
enum ActivityHeaderPicture {
    case route(RouteMapViewModel)
    /// The sport's symbol, on the activity's intensity colour as its card shows it (IOS-101); grey when the intensity
    /// isn't known.
    case sport(symbolName: String, tint: Color?)

    var map: RouteMapViewModel? {
        if case .route(let map) = self { map } else { nil }
    }
}

/// Where the parts of the top of the activity screen are, in points (MVP4-109, IOS-118). The picture reaches up behind
/// the status and navigation bars; the heights below are measured from the bars' lower edge, and `top` (the bars'
/// height) is added to them.
private struct ActivityHeaderLayout {
    /// The room for the route or the sport's symbol above the name. It stays the same however much stands under the
    /// name's top: a long title, tags or the weather push the sections down instead (IOS-120).
    let pictureRoom: Double
    /// The room the list keeps for the picture and the name below the bars; the sections start below it.
    let headerHeight: Double
    /// The picture runs on below the header, under the first sections, so that it fades out slowly.
    let pictureHeight: Double

    /// A sport's header is shorter than a map: it has nothing to look at.
    ///
    /// - Parameters:
    ///   - picture: What the header shows.
    ///   - nameHeight: The height of the name and the lines with it.
    init(_ picture: ActivityHeaderPicture, nameHeight: Double) {
        let (room, overhang): (Double, Double) = switch picture {
        case .route: (180, 260)
        case .sport: (100, 210)
        }
        pictureRoom = room
        headerHeight = room + nameHeight
        pictureHeight = headerHeight + overhang
    }

    /// How far above the name the fade starts. Its first part can hardly be seen.
    static let fadeLead = 130.0
    /// The room between the bars and the route, and the map credit.
    static let gap = 8.0
}

/// The first row of the activity screen (MVP4-109, IOS-118): the activity's name, with the place above it and the
/// sport and date under it, over the picture that ``ActivityHeaderBackdrop`` draws behind the list. A tap on a route opens the map
/// full screen, where a missing map can be asked for; the screen itself never asks. The map on the screen is still,
/// because a map that pans would take the swipes that scroll the screen.
struct ActivityHeader: View {
    let name: String
    /// Where the activity started, from Apple's geocoder; shown above the name with a compass.
    let place: String?
    /// The sport and venue under the name, a step smaller than the name and not bold.
    let sport: String?
    /// The activity's intensity colour, as on its card's sport badge; secondary when the intensity is unknown.
    let sportTint: Color?
    /// The date, under the sport; `nil` for a course, which has none.
    let date: String?
    /// The tags, as chips under the date (IOS-120).
    let tags: [ActivityTag]
    /// The weather, under the date; `nil` without one.
    let weather: ActivityWeatherLine?
    let picture: ActivityHeaderPicture
    /// The height of the status and navigation bars over the picture, from ``ActivityHeaderBackdrop``.
    let top: Double
    /// The height of the name and the lines under it, which grows with the text size. The route stays above the fade.
    @Binding var nameHeight: Double
    /// Opens the map full screen. The destination is the screen's, outside its list: a list makes its rows only when
    /// they are on screen, so a destination in one can be missed.
    let onShowMap: () -> Void

    var body: some View {
        Section {
            Color.clear
                .frame(height: top + ActivityHeaderLayout(picture, nameHeight: nameHeight).headerHeight)
                .overlay { mapAccess }
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 2) {
                        if let place {
                            // Not a `Label`: in a list row it keeps the list's wide column for the icon.
                            HStack(spacing: 4) {
                                Image(systemName: "location.north.circle").accessibilityHidden(true)
                                Text(place)
                            }
                            .appFont(.subheadline)
                            .foregroundStyle(.primary)
                        }
                        Text(name)
                            .appFont(.largeTitle.bold())
                            .accessibilityAddTraits(.isHeader)
                        if let sport {
                            Text(sport)
                                .appFont(.title)
                                .foregroundStyle(sportTint ?? .secondary)
                                // Close under the name, as one heading: the large title's line height leaves room enough.
                                .padding(.top, -6)
                        }
                        if let date {
                            Text(date)
                                .appFont(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        if !tags.isEmpty {
                            TagFlowLayout {
                                ForEach(tags, id: \.self) { tag in
                                    Text(tag.displayName)
                                        .appFont(.footnote.weight(.semibold))
                                        .lineLimit(1)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 4)
                                        .background(.regularMaterial, in: Capsule())
                                }
                            }
                            .padding(.top, 6)
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel("Tags")
                            .accessibilityValue(tags.map(\.displayName).formatted(.list(type: .and)))
                        }
                        if let weather {
                            ActivityWeatherView(weather: weather)
                                .padding(.top, 8)
                        }
                    }
                    .allowsHitTesting(false)
                    .padding(.horizontal, 20)
                    // At its own height, so that the row follows it rather than squeezing it.
                    .fixedSize(horizontal: false, vertical: true)
                    .onGeometryChange(for: Double.self, of: { Double($0.size.height) }) { nameHeight = $0 }
                }
                // Below the bars, in line with the back button's edge.
                .overlay(alignment: .topTrailing) {
                    if case .ready = picture.map?.state {
                        MapCredit()
                            .padding(.top, top + ActivityHeaderLayout.gap)
                            .padding(.trailing, 20)
                    }
                }
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
        #if os(iOS)
        .listSectionMargins(.horizontal, 0)
        .listSectionMargins(.top, 0)
        #endif
    }

    /// The tap that opens the map, wherever there is a route: without the map's blocks the full screen says where a
    /// map comes from.
    @ViewBuilder
    private var mapAccess: some View {
        switch picture.map?.state {
        case .ready?:
            mapButton(label: "Map of the route")
        case .noMap?, .outsideMaps?, .failed?:
            mapButton(label: "Route")
        case .idle?, nil:
            EmptyView()
        }
    }

    private func mapButton(label: String) -> some View {
        Button(action: onShowMap) { Color.clear.contentShape(Rectangle()) }
            .buttonStyle(.plain)
            .accessibilityLabel(label)
            .accessibilityHint("Opens the map full screen.")
    }
}

/// Draws the header's picture behind the screen's list, from the top of the display, fading into the background below
/// the name. The picture stays where it is while the list scrolls over it, blurring and darkening until, once the
/// header has scrolled away, only the background is left. Without a picture (while the screen still looks for a route) the list
/// is left as it is.
struct ActivityHeaderBackdrop: ViewModifier {
    let picture: ActivityHeaderPicture?
    let nameHeight: Double
    /// The height of the status and navigation bars over the picture, measured here and read by ``ActivityHeader``.
    @Binding var top: Double
    /// Set when the name over the picture has scrolled away.
    @Binding var isScrolledAway: Bool
    /// How far the list has scrolled, no further than the picture reaches. Kept here, so that scrolling doesn't redraw
    /// the screen's content.
    @State private var offset = 0.0

    /// The height from `lead` above the name to the bottom of the picture.
    private func heightBelowName(_ layout: ActivityHeaderLayout, plus lead: Double) -> Double {
        layout.pictureHeight - layout.pictureRoom + lead
    }

    /// How blurred the picture is once the header has scrolled away, in points.
    private static let maximumBlur = 24.0

    /// How far the picture has gone into the background: 0 at the top, 1 once the list has scrolled `distance` (the
    /// header's height under the bars), eased so the start is gentle.
    static func progress(offset: Double, over distance: Double) -> Double {
        guard distance > 0 else { return 0 }
        let linear = min(max(offset / distance, 0), 1)
        return linear * linear * (3 - 2 * linear)
    }

    /// The background's opacity along the fade: an S-curve, so neither end shows an edge.
    static let fade: [(location: Double, opacity: Double)] = [
        (0, 0), (0.08, 0.02), (0.16, 0.08), (0.25, 0.22), (0.35, 0.45), (0.46, 0.67), (0.58, 0.83), (0.72, 0.93),
        (0.86, 0.98), (1, 1),
    ]

    func body(content: Content) -> some View {
        let layout = picture.map { ActivityHeaderLayout($0, nameHeight: nameHeight) }
        let reach = top + (layout?.pictureHeight ?? 0)
        content
            .scrollContentBackground(picture == nil ? .automatic : .hidden)
            .background(alignment: .top) {
                if let picture, let layout {
                    let progress = Self.progress(offset: offset, over: top + layout.headerHeight)
                    ZStack(alignment: .top) {
                        background
                        drawing(picture, layout: layout)
                            // Pulled down past the top, the picture stretches rather than leaving a gap.
                            .scaleEffect(1 + max(-offset, 0) / reach, anchor: .top)
                    }
                    // Blurred with its background as one layer, so the half-clear sport colour keeps its shade.
                    .compositingGroup()
                    .blur(radius: Self.maximumBlur * progress, opaque: true)
                    .overlay { background.opacity(progress) }
                    .ignoresSafeArea()
                }
            }
            .contentMargins(.top, picture == nil ? nil : 0, for: .scrollContent)
            .ignoresSafeArea(edges: picture == nil ? [] : .top)
            // Where the picture reaches under the bars, this view's safe area at the top is the bars' height.
            .onGeometryChange(for: Double.self, of: { Double($0.safeAreaInsets.top) }) { top = $0 }
            // The title bar's blur would lie over the picture.
            .scrollEdgeEffectHidden(picture != nil && !isScrolledAway, for: .top)
            .onScrollGeometryChange(for: Double.self) { [hasPicture = picture != nil] geometry in
                !hasPicture ? 0 : min(Double(geometry.contentOffset.y + geometry.contentInsets.top), reach)
            } action: { _, new in
                offset = new
                isScrolledAway = layout.map { new > top + $0.headerHeight - 100 } ?? false
            }
            // The picture comes once the screen has looked for a route, with the list still at the top; the offset
            // may not change then, so the flag is set here.
            .onChange(of: picture == nil) { isScrolledAway = false }
    }

    private func drawing(_ picture: ActivityHeaderPicture, layout: ActivityHeaderLayout) -> some View {
        Group {
            switch picture {
            case .route(let map):
                RouteMapView(
                    viewModel: map, topInset: top + ActivityHeaderLayout.gap,
                    // Down to the name's line: the margin `RouteMapPlan.fill` leaves is the room between the route and
                    // the name.
                    bottomInset: heightBelowName(layout, plus: 0), showsCredit: false, sketchesWithoutMap: true,
                    showsLabels: false
                )
            case .sport(let symbolName, let tint):
                ZStack(alignment: .top) {
                    (tint ?? Color.gray).opacity(0.45)
                    Image(systemName: symbolName)
                        .font(.system(size: 64, weight: .semibold))
                        .foregroundStyle((tint ?? Color.gray).opacity(0.9))
                        // In the middle between the bars and the name.
                        .frame(height: layout.pictureRoom)
                        .padding(.top, top)
                }
            }
        }
        .frame(height: top + layout.pictureHeight)
        .overlay(alignment: .bottom) {
            LinearGradient(
                stops: Self.fade.map { .init(color: background.opacity($0.opacity), location: $0.location) },
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: heightBelowName(layout, plus: ActivityHeaderLayout.fadeLead))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(picture.map == nil)
    }

    /// The colour behind the list's sections, so the picture ends without an edge.
    private var background: Color {
        #if os(iOS)
        Color(uiColor: .systemGroupedBackground)
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }
}

/// The short credit on a route's map, which leaves after a few seconds. The OpenStreetMap Foundation's attribution
/// guidelines allow that when the credit stays findable in the app, which it does under More ▸ Map Data.
struct MapCredit: View {
    @State private var isShown = true

    var body: some View {
        Link("© OpenStreetMap", destination: MapDataView.openStreetMapCopyright)
            .appFont(.caption2)
            .foregroundStyle(.secondary)
            .buttonStyle(.borderless)
            // The map under it is light, in the dark appearance too.
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(.regularMaterial, in: Capsule())
            .opacity(isShown ? 1 : 0)
            .allowsHitTesting(isShown)
            .accessibilityHidden(!isShown)
            .task {
                // The guidelines ask for five seconds on screen; the map takes a moment to draw first.
                try? await Task.sleep(for: .seconds(8))
                if !Task.isCancelled { withAnimation { isShown = false } }
            }
    }
}

/// The route on a map that can be panned and zoomed.
struct ActivityRouteMapScreen: View {
    @State private var viewModel: RouteMapViewModel

    private let title: String

    init(line: Route, library: MapLibrary, supply: RouteMapViewModel.Supply, title: String = "Route") {
        _viewModel = State(initialValue: RouteMapViewModel(route: line, library: library, supply: supply))
        self.title = title
    }

    var body: some View {
        RouteMapView(viewModel: viewModel, topInset: 0, bottomInset: 0, showsCredit: false)
            .ignoresSafeArea(edges: .bottom)
            .overlay(alignment: .topTrailing) {
                if case .ready = viewModel.state {
                    MapCredit().padding(8)
                }
            }
            .navigationTitle(title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            // Panning the map downwards must not close the sheet.
            .interactiveDismissDisabled()
    }
}
