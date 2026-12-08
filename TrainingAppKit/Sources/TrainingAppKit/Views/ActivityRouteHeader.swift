import MapLibrary
import SwiftUI
import Tracks
import TrainingCore

/// What the activity sheet needs to put a route on a map (MVP4-109). Set once on the app's tabs and read by every
/// activity sheet, wherever it is opened from.
/// A class, so that the environment sees the same one from render to render.
final class ActivityRouteSource {
    let library: MapLibrary
    let route: @MainActor (UUID) async throws -> ActivityRoute?

    init(library: MapLibrary, route: @escaping @MainActor (UUID) async throws -> ActivityRoute?) {
        self.library = library
        self.route = route
    }
}

extension EnvironmentValues {
    /// `nil` where there are no maps (the Mac, previews): the activity sheet then shows none.
    @Entry var activityRouteSource: ActivityRouteSource?
}

/// Where the parts of the activity sheet's map are, in points from the sheet's top (MVP4-109).
private enum ActivityRouteLayout {
    /// The room the sheet's list keeps for the map and the name; the sections start below it.
    static let headerHeight = 340.0
    /// The map runs on below the header, under the first sections, so that it fades out slowly.
    static let mapHeight = 600.0
    /// How far above the name the fade starts. Its first part can hardly be seen.
    static let fadeLead = 130.0
    /// Room for the sheet's grabber.
    static let topInset = 24.0
}

/// The first row of the activity sheet for a workout with a route (MVP4-109): the activity's name over the map that
/// ``ActivityRouteBackdrop`` draws behind the list. A tap opens the map full screen. The map in the sheet is still,
/// because a map that pans would take the swipes that scroll the sheet and close it.
struct ActivityRouteHeader: View {
    let name: String
    let map: RouteMapViewModel
    /// The name's height, which grows with the text size. The route stays above the fade.
    @Binding var nameHeight: Double
    /// Opens the map full screen. The destination is the sheet's, outside its list: a list makes its rows only when
    /// they are on screen, so a destination in one can be missed.
    let onShowMap: () -> Void

    var body: some View {
        Section {
            Color.clear
                .frame(height: ActivityRouteLayout.headerHeight)
                .overlay { mapAccess }
                .overlay(alignment: .bottomLeading) {
                    Text(name)
                        .font(.largeTitle.bold())
                        .accessibilityAddTraits(.isHeader)
                        .allowsHitTesting(false)
                        .padding(.horizontal, 20)
                        .onGeometryChange(for: Double.self, of: { Double($0.size.height) }) { nameHeight = $0 }
                }
                // In from the corner, which the sheet rounds off.
                .overlay(alignment: .topTrailing) {
                    if case .ready = map.state {
                        MapCredit()
                            .padding(.top, 14)
                            .padding(.trailing, 28)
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

    /// The tap that opens the map, where there is a map; where there is none, VoiceOver says so.
    @ViewBuilder
    private var mapAccess: some View {
        switch map.state {
        case .ready:
            Button(action: onShowMap) { Color.clear.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .accessibilityLabel("Map of the route")
                .accessibilityHint("Opens the map full screen.")
        case .idle:
            EmptyView()
        case .noMap, .outsideMaps, .failed:
            Color.clear
                .accessibilityElement()
                .accessibilityLabel("No map of the route")
        }
    }
}

/// Draws the route's map behind the sheet's list, scrolling with it and fading into the sheet's background below the
/// name. Without a map the list is left as it is.
struct ActivityRouteBackdrop: ViewModifier {
    let map: RouteMapViewModel?
    let nameHeight: Double
    /// Set when the name over the map has scrolled away.
    @Binding var isScrolledAway: Bool
    /// How far the list has scrolled, no further than the map reaches. Kept here, so that scrolling doesn't redraw
    /// the sheet's content.
    @State private var offset = 0.0

    /// The height from `lead` above the name to the bottom of the map.
    private func heightBelowName(plus lead: Double) -> Double {
        ActivityRouteLayout.mapHeight - ActivityRouteLayout.headerHeight + nameHeight + lead
    }

    /// The background's opacity along the fade: an S-curve, so neither end shows an edge.
    private static let fade: [(location: Double, opacity: Double)] = [
        (0, 0), (0.08, 0.02), (0.16, 0.08), (0.25, 0.22), (0.35, 0.45), (0.46, 0.67), (0.58, 0.83), (0.72, 0.93),
        (0.86, 0.98), (1, 1),
    ]

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(map == nil ? .automatic : .hidden)
            .background(alignment: .top) {
                if let map {
                    ZStack(alignment: .top) {
                        background.ignoresSafeArea()
                        picture(map)
                            // Pulled down past the top, the map stretches rather than leaving a gap.
                            .scaleEffect(1 + max(-offset, 0) / ActivityRouteLayout.mapHeight, anchor: .top)
                            .offset(y: -max(offset, 0))
                    }
                }
            }
            .contentMargins(.top, map == nil ? nil : 0, for: .scrollContent)
            .ignoresSafeArea(edges: map == nil ? [] : .top)
            // The title bar's blur would lie over the map.
            .scrollEdgeEffectHidden(map != nil && !isScrolledAway, for: .top)
            .onScrollGeometryChange(for: Double.self) { [hasMap = map != nil] geometry in
                !hasMap ? 0 : min(Double(geometry.contentOffset.y + geometry.contentInsets.top), ActivityRouteLayout.mapHeight)
            } action: { _, new in
                offset = new
                isScrolledAway = new > ActivityRouteLayout.headerHeight - 100
            }
    }

    private func picture(_ map: RouteMapViewModel) -> some View {
        RouteMapView(
            viewModel: map, topInset: ActivityRouteLayout.topInset,
            // Down to the name's line: the margin `RouteMapPlan.fill` leaves is the room between the route and the name.
            bottomInset: heightBelowName(plus: 0), showsCredit: false
        )
        .frame(height: ActivityRouteLayout.mapHeight)
        .overlay(alignment: .bottom) {
            LinearGradient(
                stops: Self.fade.map { .init(color: background.opacity($0.opacity), location: $0.location) },
                startPoint: .top, endPoint: .bottom
            )
            .frame(height: heightBelowName(plus: ActivityRouteLayout.fadeLead))
        }
        .allowsHitTesting(false)
    }

    /// The colour behind the list's sections, so the map ends without an edge.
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
private struct MapCredit: View {
    @State private var isShown = true

    var body: some View {
        Link("© OpenStreetMap", destination: MapDataView.openStreetMapCopyright)
            .font(.caption2)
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

    init(line: Route, library: MapLibrary) {
        _viewModel = State(initialValue: RouteMapViewModel(route: line, library: library))
    }

    var body: some View {
        RouteMapView(viewModel: viewModel, topInset: 0, bottomInset: 0, showsCredit: false)
            .ignoresSafeArea(edges: .bottom)
            .overlay(alignment: .topTrailing) {
                if case .ready = viewModel.state {
                    MapCredit().padding(8)
                }
            }
            .navigationTitle("Route")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            // Panning the map downwards must not close the sheet.
            .interactiveDismissDisabled()
    }
}
