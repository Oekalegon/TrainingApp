import SwiftUI

/// The banner at the bottom of the Dashboard and the week screen (IOS-116): connecting Health, allowing distance or
/// routes, the Watch's permission, or iCloud. One at a time, chosen by ``MicroCycleViewModel/bottomBanner(showsCalendar:)``.
///
/// Both screens show the same banner from the same view model, so one dismissed or answered on either is gone from
/// both. It was on the week screen only, from before the Dashboard was the first tab, where the routes banner
/// (MAC-108) went unseen.
struct BottomBannerInset: ViewModifier {
    let viewModel: MicroCycleViewModel
    /// `false` while the week screen shows its empty state, which has its own "Connect Health Data" button; the
    /// Dashboard passes `true`, having no such state.
    let showsCalendar: Bool
    /// Opens the More tab's Apple Watch synchronisation screen, from the Watch permission banner's button.
    let onShowWatchSettings: () -> Void
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content
            // MVP2-117: an inset rather than an overlay, so the last card can still scroll clear of the banner; at the
            // bottom, so the large title and the week swipe aren't touched.
            .safeAreaInset(edge: .bottom) {
                banner
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
            .animation(.default, value: current)
    }

    private var current: MicroCycleViewModel.BottomBanner? {
        viewModel.bottomBanner(showsCalendar: showsCalendar)
    }

    @ViewBuilder
    private var banner: some View {
        switch current {
        case .connectHealth:
            HealthConnectBanner(
                isConnecting: viewModel.isRefreshing,
                onConnect: { Task { await viewModel.connectHealthData() } },
                onDismiss: { viewModel.onboarding.dismissHealthBanner() }
            )
        case .allowDistance:
            HealthDistanceBanner(
                isUpdating: viewModel.isAllowingHealthData || viewModel.isResyncing,
                onAllow: { Task { await viewModel.allowMoreHealthData() } },
                onDismiss: { viewModel.onboarding.dismissDistanceBanner() }
            )
        case .allowRoutes:
            HealthRouteBanner(
                isAsking: viewModel.isAllowingRoutes,
                onAllow: { Task { await viewModel.allowRoutes() } },
                onDismiss: { viewModel.onboarding.dismissRouteBanner() }
            )
        case .allowCadence:
            HealthCadenceBanner(
                isAsking: viewModel.isAllowingCadence,
                onAllow: { Task { await viewModel.allowCadence() } },
                onDismiss: { viewModel.onboarding.dismissCadenceBanner() }
            )
        case .watchPermission:
            WatchPermissionBanner(
                onShowWatchSettings: onShowWatchSettings,
                onDismiss: { viewModel.dismissWatchPermissionBanner() }
            )
        case .iCloud:
            ICloudUnavailableBanner(
                onOpenSettings: { SystemSettings.url.map { openURL($0) } },
                onDismiss: { viewModel.onboarding.dismissICloudBanner() }
            )
        case nil:
            EmptyView()
        }
    }
}

extension View {
    /// Shows ``MicroCycleViewModel/bottomBanner(showsCalendar:)`` at the bottom of the screen (IOS-116); see
    /// ``BottomBannerInset``.
    func bottomBanner(
        _ viewModel: MicroCycleViewModel, showsCalendar: Bool, onShowWatchSettings: @escaping () -> Void
    ) -> some View {
        modifier(BottomBannerInset(viewModel: viewModel, showsCalendar: showsCalendar, onShowWatchSettings: onShowWatchSettings))
    }
}
