import SwiftUI
import TrainingAppKit
import UserNotifications

/// Starts watching Health for new workouts at launch (MVP2-121). HealthKit's background delivery
/// launches the app for a new workout without ever showing a window, so this can't wait for the
/// launch view: it has to register the observer query as soon as the process starts.
///
/// Also becomes the notification center's delegate before the launch ends, so a tap on a new-workout notification
/// (IOS-174) that launched the app still opens the workout.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = WorkoutNotificationDelegate.shared
        Task { @MainActor in
            if let environment = try? await TrainingAppEnvironment.shared() {
                await environment.startWorkoutObservation()
            }
        }
        return true
    }
}

@main
struct TrainingAppApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var environment: TrainingAppEnvironment?
    /// The maps on the phone (MVP4-101), kept in the app's Documents.
    @State private var mapLibrary = MapLibrary()

    var body: some Scene {
        WindowGroup {
            if let environment {
                AppTabView(
                    model: environment.model, refresher: environment, watchSync: environment.watchSync,
                    watchZoneSync: environment.watchZoneSync,
                    watchCues: environment.watchCueSync,
                    watchScreens: environment.watchScreenSync,
                    mapLibrary: mapLibrary,
                    iCloud: CloudKitAccountChecker(containerIdentifier: TrainingAppEnvironment.cloudKitContainerIdentifier),
                    workoutInspector: environment.workoutInspector,
                    macUpload: environment.macUpload,
                    workoutNotifier: environment.workoutNotifier
                )
            } else {
                LaunchingView(onReady: { environment = $0 })
            }
        }
    }
}

/// Builds the app's `TrainingAppEnvironment` asynchronously, then hands it back to
/// `TrainingAppApp`. Shows why when the stores can't be opened, with a way to try again, rather than
/// loading forever.
private struct LaunchingView: View {
    let onReady: (TrainingAppEnvironment) -> Void
    @State private var failure: String?
    @State private var attempt = 0

    var body: some View {
        Group {
            if let failure {
                ContentUnavailableView {
                    Label("Couldn't Open Your Training Data", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(failure)
                } actions: {
                    Button("Try Again") {
                        self.failure = nil
                        attempt += 1
                    }
                }
            } else {
                ProgressView("Loading…")
            }
        }
        .task(id: attempt) {
            do {
                let environment = try await TrainingAppEnvironment.shared()
                onReady(environment)
                // Runs stored before best efforts were worked out get them (IOS-140); it doesn't hold up the app.
                environment.backfillStoredActivities()
            } catch {
                failure = String(describing: error)
            }
        }
    }
}
