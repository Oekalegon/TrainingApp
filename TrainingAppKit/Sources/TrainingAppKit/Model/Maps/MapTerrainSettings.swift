import MapUI
import Observation
import SwiftUI

/// The two switches for the land on the maps (IOS-165): hill shading and contour lines, each on until the athlete turns it off, kept
/// on the device and for every map. The map style says how and from which zoom.
enum MapTerrainSettings {
    /// The `UserDefaults` key of the hill shading switch.
    static let hillShadeKey = "mapHillShading"
    /// The `UserDefaults` key of the contour lines switch.
    static let contoursKey = "mapContourLines"
}

/// Counts the changes of the height grids here, so the maps draw the land again when grids arrive or are made (IOS-165).
@MainActor
@Observable
final class MapTerrainState {
    static let shared = MapTerrainState()

    /// Goes up with every change of the grids.
    private(set) var revision = 0

    /// The grids changed: the maps forget the ones they read and draw again.
    func heightsChanged() {
        MapHeights.app.reload()
        revision += 1
    }
}

/// Gives the maps below the app's heights and the athlete's switches (IOS-165).
struct AppMapTerrain: ViewModifier {
    @AppStorage(MapTerrainSettings.hillShadeKey) private var hillShade = true
    @AppStorage(MapTerrainSettings.contoursKey) private var contours = true

    func body(content: Content) -> some View {
        content.mapTerrain(
            MapTerrain(heights: MapHeights.app, hillShade: hillShade, contours: contours, revision: MapTerrainState.shared.revision))
    }
}

extension View {
    /// Shades the land and draws contour lines on the maps below, from the height grids here, as the athlete's switches say (IOS-165).
    func appMapTerrain() -> some View {
        modifier(AppMapTerrain())
    }
}

/// The two switches, for a form: in More ▸ Map Data and the Map Type sheet on the iPhone.
struct MapTerrainToggles: View {
    @AppStorage(MapTerrainSettings.hillShadeKey) private var hillShade = true
    @AppStorage(MapTerrainSettings.contoursKey) private var contours = true

    var body: some View {
        Toggle("Hill Shading", isOn: $hillShade)
        Toggle("Contour Lines", isOn: $contours)
    }
}

#if os(macOS)
/// The two switches in the Mac's View menu (IOS-165).
public struct MapTerrainCommands: Commands {
    @AppStorage(MapTerrainSettings.hillShadeKey) private var hillShade = true
    @AppStorage(MapTerrainSettings.contoursKey) private var contours = true

    public init() {}

    public var body: some Commands {
        CommandGroup(after: .toolbar) {
            Section {
                Toggle("Hill Shading", isOn: $hillShade)
                Toggle("Contour Lines", isOn: $contours)
            }
        }
    }
}
#endif
