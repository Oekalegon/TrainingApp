import Foundation
import Observation
import UserNotifications

/// ``WorkoutNotificationPosting`` on `UNUserNotificationCenter` (IOS-174).
@MainActor
public struct UserNotificationPoster: WorkoutNotificationPosting {
    public init() {}

    private var center: UNUserNotificationCenter { .current() }

    public func permission() async -> WorkoutNotificationPermission {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: .notDetermined
        case .denied: .denied
        default: .allowed
        }
    }

    public func requestPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    public func post(_ notification: WorkoutNotification) async {
        let content = UNMutableNotificationContent()
        content.title = notification.title
        if let subtitle = notification.subtitle { content.subtitle = subtitle }
        content.body = notification.body
        content.sound = .default
        content.userInfo = [WorkoutNotification.activityIDKey: notification.activityID.uuidString]
        let request = UNNotificationRequest(
            identifier: "newWorkout.\(notification.activityID.uuidString)", content: content, trigger: nil)
        try? await center.add(request)
    }
}

/// Where a tapped new-workout notification (IOS-174) leaves the activity to open, until the app's tabs open it.
///
/// The app delegate is the notification center's delegate; a tap can come before the UI exists (the app was not
/// running), so the id waits here.
@Observable @MainActor
public final class WorkoutNotificationRouter {
    public static let shared = WorkoutNotificationRouter()

    /// The activity to open; the tabs set it back to `nil` once they have.
    public var pendingActivityID: UUID?

    public init() {}
}

/// The notification center's delegate: a tap on a new-workout notification opens the activity (IOS-174). Set it as
/// `UNUserNotificationCenter.current().delegate` at launch, before the launch finishes, or a tap that launched the
/// app is missed.
public final class WorkoutNotificationDelegate: NSObject, UNUserNotificationCenterDelegate, Sendable {
    public static let shared = WorkoutNotificationDelegate()

    /// The completion-handler form, called back on the main queue: UIKit asserts when the async form finishes on
    /// another thread, which crashed the app on a tap.
    public func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        let id = WorkoutNotification.activityID(fromUserInfo: response.notification.request.content.userInfo)
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                if let id { WorkoutNotificationRouter.shared.pendingActivityID = id }
            }
            completionHandler()
        }
    }

    /// Only posted in the background; one that arrives as the app opens is shown as a banner all the same.
    public func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping @Sendable (UNNotificationPresentationOptions) -> Void
    ) {
        DispatchQueue.main.async { completionHandler([.banner, .list, .sound]) }
    }
}
