import SwiftUI
import TrainingAppKit

/// The Mac planning app (MAC-100, `docs/design/mac-app.md`): a month calendar on the planning data
/// synced through iCloud, and a window per planned workout.
@main
struct TrainingMacApp: App {
    @State private var session = Self.makeSession()

    var body: some Scene {
        Window("Calendar", id: "calendar") {
            PlanningWindowView(session: session)
        }
        WindowGroup("Workout", for: UUID.self) { $planID in
            PlanWindowView(session: session, planID: planID)
        }
        .defaultSize(width: 460, height: 640)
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
