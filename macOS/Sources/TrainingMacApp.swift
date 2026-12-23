import SwiftUI
import TrainingAppKit

/// The Mac planning app (MAC-100, `docs/design/mac-app.md`): a month calendar on the planning data
/// synced through iCloud.
@main
struct TrainingMacApp: App {
    @State private var session = Self.makeSession()

    var body: some Scene {
        Window("Calendar", id: "calendar") {
            PlanningWindowView(session: session)
        }
        // Hill Shading and Contour Lines in the View menu (IOS-165).
        .commands {
            TextSizeCommands()
            MapTerrainCommands()
        }
        // The server for Claude (KIT-18).
        Settings {
            ServerSettingsView(session: session)
        }
    }

    /// The app's own stores; in a debug build, `-sampleData` runs on made-up plans in memory instead,
    /// without touching the stores or iCloud.
    private static func makeSession() -> PlanningSession {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-sampleData") {
            return .sample()
        }
        #endif
        return PlanningSession()
    }
}
