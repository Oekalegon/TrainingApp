import SwiftUI

/// Shown at the bottom of the Dashboard and the week screen (IOS-116) when Health is connected but the athlete was never asked to
/// allow workout routes (MAC-108): every install that connected before the app read them. With routes the
/// Mac can make the maps for the places the athlete trains (MVP4-106).
///
/// Dismissing it hides it for good (``OnboardingViewModel/dismissRouteBanner()``). It goes away on its
/// own once the athlete has answered the Health sheet, allowing or not.
struct HealthRouteBanner: View {
    let isAsking: Bool
    let onAllow: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        PermissionBanner(
            symbolName: "point.bottomleft.forward.to.point.topright.scurvepath",
            title: "Allow workout routes",
            message: "With your routes, the Mac app can make maps of the places you train. Routes stay on your devices and go to your Mac only over your own network.",
            actionTitle: "Allow Routes",
            onAction: onAllow,
            isActionEnabled: !isAsking,
            dismissLabel: "Dismiss Allow Routes Notice",
            onDismiss: onDismiss
        )
    }
}
