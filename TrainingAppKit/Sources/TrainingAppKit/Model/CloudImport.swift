import Combine
import CoreData
import Foundation
import SwiftUI

/// Notices that iCloud brought changes into the synced store (MAC-100), so what another device planned
/// shows without restarting the app.
enum CloudImport {
    /// Whether a CloudKit event means there may be new data: an import that finished and succeeded.
    /// Exports are this device's own changes, and setup brings nothing.
    static func bringsChanges(
        type: NSPersistentCloudKitContainer.EventType, endDate: Date?, succeeded: Bool
    ) -> Bool {
        type == .import && endDate != nil && succeeded
    }

    /// An import starting or ending.
    struct Progress: Sendable {
        let id: UUID
        let hasEnded: Bool
        /// Whether it ended having brought the changes in.
        let succeeded: Bool
    }

    /// Every start and end of an import, on the main queue.
    static func progress(center: NotificationCenter = .default) -> AnyPublisher<Progress, Never> {
        center.publisher(for: NSPersistentCloudKitContainer.eventChangedNotification)
            .compactMap { notification -> Progress? in
                let key = NSPersistentCloudKitContainer.eventNotificationUserInfoKey
                guard let event = notification.userInfo?[key] as? NSPersistentCloudKitContainer.Event,
                      event.type == .import
                else { return nil }
                return Progress(id: event.identifier, hasEnded: event.endDate != nil, succeeded: event.succeeded)
            }
            .receive(on: DispatchQueue.main)
            .eraseToAnyPublisher()
    }

    /// Fires on the main run loop once imports have been quiet for a moment: iCloud often delivers
    /// several in a row.
    static func publisher(center: NotificationCenter = .default) -> AnyPublisher<Void, Never> {
        center.publisher(for: NSPersistentCloudKitContainer.eventChangedNotification)
            .compactMap { notification -> Void? in
                let key = NSPersistentCloudKitContainer.eventNotificationUserInfoKey
                guard let event = notification.userInfo?[key] as? NSPersistentCloudKitContainer.Event,
                      bringsChanges(type: event.type, endDate: event.endDate, succeeded: event.succeeded)
                else { return nil }
                return ()
            }
            .debounce(for: .seconds(2), scheduler: RunLoop.main)
            .eraseToAnyPublisher()
    }
}

private struct CloudImportObserver: ViewModifier {
    let action: () -> Void
    /// Kept in state: a publisher made anew in `body` would lose its pending debounce.
    @State private var changes = CloudImport.publisher()

    func body(content: Content) -> some View {
        content.onReceive(changes) { action() }
    }
}

extension View {
    /// Runs `action` after iCloud brought changes into the synced store.
    func onCloudImport(perform action: @escaping () -> Void) -> some View {
        modifier(CloudImportObserver(action: action))
    }
}
