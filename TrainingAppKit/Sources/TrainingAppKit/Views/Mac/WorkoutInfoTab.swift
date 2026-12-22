#if os(macOS)
import SwiftUI

/// A tab of the Mac's workout info panel (MAC-112): one per section of the iPhone's activity and Planned Workout views.
/// Only the summary tab has the summary; the map and the elevation profile stay above the tabs.
enum WorkoutInfoTab: String, CaseIterable, Identifiable {
    case summary
    case heartRate
    case pace
    case splits
    case power
    case elevation
    case steps
    case zones
    case dynamics

    var id: Self { self }

    /// The tab's name, as a tooltip and above its contents. A ride has a speed rather than a pace, and only its cadence.
    func title(isSpeed: Bool = false, isCadenceOnly: Bool = false) -> String {
        switch self {
        case .summary: "Summary"
        case .heartRate: "Heart Rate"
        case .pace: isSpeed ? "Speed" : "Pace"
        case .splits: "Splits"
        case .power: "Power"
        case .elevation: "Elevation"
        case .steps: "Steps"
        case .zones: "Expected Time in Zones"
        case .dynamics: isCadenceOnly ? "Cadence" : "Running Dynamics"
        }
    }

    var symbolName: String {
        switch self {
        case .summary: "info.circle"
        case .heartRate: "heart"
        case .pace: "speedometer"
        case .splits: "chart.bar.xaxis"
        case .power: "bolt"
        case .elevation: "mountain.2"
        case .steps: "list.bullet.rectangle"
        case .zones: "chart.bar.doc.horizontal"
        case .dynamics: "figure.run"
        }
    }
}

/// The row of icon tabs over the info panel's contents, like the sidebar's (MAC-106), with the shown tab's name under it,
/// and the workout's ⋯ menu at its end.
struct WorkoutInfoTabBar<MoreMenu: View>: View {
    let tabs: [WorkoutInfoTab]
    @Binding var selection: WorkoutInfoTab
    /// The name of each tab, as the workout's sport calls it.
    let title: (WorkoutInfoTab) -> String
    @ViewBuilder let menu: () -> MoreMenu

    var body: some View {
        VStack(spacing: 6) {
            if tabs.count > 1 {
                Picker("Show", selection: $selection) {
                    ForEach(tabs) { tab in
                        Image(systemName: tab.symbolName)
                            .accessibilityLabel(title(tab))
                            .help(title(tab))
                            .tag(tab)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            Text(title(selection))
                .appFont(.headline)
                .accessibilityAddTraits(.isHeader)
        }
        .frame(maxWidth: .infinity)
        .overlay(alignment: .topTrailing) {
            menu().padding(.trailing, 12)
        }
        .padding(.vertical, 8)
    }
}

#endif
