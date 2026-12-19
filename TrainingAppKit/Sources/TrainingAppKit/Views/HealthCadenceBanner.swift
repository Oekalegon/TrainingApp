import SwiftUI

/// Shown at the bottom of the Dashboard and the week screen when Health is connected but the athlete was never asked to
/// allow step counts and cycling cadence (IOS-130), running dynamics or power (IOS-128), or body mass (IOS-188): every install
/// that connected before the app read them. The cadence, running dynamics and power over time, and the watts per
/// kilogram, come from them.
///
/// Dismissing it hides it for good (``OnboardingViewModel/dismissCadenceBanner()``). It goes away on its own once the
/// athlete has answered the Health sheet, allowing or not.
struct HealthCadenceBanner: View {
    let isAsking: Bool
    let onAllow: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        PermissionBanner(
            symbolName: "shoeprints.fill",
            title: "Allow cadence and power",
            message: "Training can keep the cadence, running form and power of your runs and rides over time, and show watts per kilogram from your body mass, once Health allows them.",
            actionTitle: "Allow Cadence",
            onAction: onAllow,
            isActionEnabled: !isAsking,
            dismissLabel: "Dismiss Allow Cadence Notice",
            onDismiss: onDismiss
        )
    }
}
