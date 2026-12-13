import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// More ▸ Notifications (IOS-174): the switch for the new-workout notification, on by default. Turning it on asks for
/// permission if the athlete was never asked; when iOS has notifications off for the app, says so, with a way to
/// Settings.
struct NotificationSettingsView: View {
    let notifier: NewWorkoutNotifier
    @State private var isEnabled = true
    @State private var permission: WorkoutNotificationPermission?
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        Form {
            Section {
                Toggle("New Workouts", isOn: $isEnabled)
            } footer: {
                Text("When a workout arrives from Health or your Apple Watch while Training isn't open: its sport, name, duration, distance and load. Tap it to open the workout.")
            }
            if isEnabled, permission == .denied {
                Section {
                    Button("Allow Notifications in Settings") { settingsURL.map { openURL($0) } }
                } footer: {
                    Text("Notifications are turned off for Training in Settings.")
                }
            }
        }
        .navigationTitle("Notifications")
        .onAppear { isEnabled = notifier.isEnabled }
        .onChange(of: isEnabled) { _, isOn in
            notifier.isEnabled = isOn
            guard isOn else { return }
            Task {
                await notifier.requestPermissionIfNeeded()
                permission = await notifier.permission()
            }
        }
        // Back from Settings, the answer may have changed.
        .task(id: scenePhase) { permission = await notifier.permission() }
    }

    private var settingsURL: URL? {
        #if canImport(UIKit)
        URL(string: UIApplication.openNotificationSettingsURLString)
        #else
        nil
        #endif
    }
}
