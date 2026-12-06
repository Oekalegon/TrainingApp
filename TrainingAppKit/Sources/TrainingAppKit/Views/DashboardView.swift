import SwiftUI

/// The Dashboard tab (IOS-109, see `docs/design/ios-redesign.md`): the first tab. It is the empty screen with its title
/// until its cards come: the current plan and the form card (IOS-110), then the next workout, the latest activities and
/// the first race (IOS-111).
struct DashboardView: View {
    var body: some View {
        NavigationStack {
            Color.clear
                .navigationTitle("Dashboard")
        }
    }
}
