import SwiftUI

/// A small page-indicator dot row, shared by every hand-rolled carousel in this app
/// (`GraphPanelPagerView`/`GraphPanelStaticPreview`'s week-graph panel, `SportStatsPagerView`,
/// `HeartRateZoneDetailView`'s chart card) so a change to the dot styling can't drift between them.
/// The unselected dots are at 25% opacity: fainter ones read as nearly invisible at this tiny 5pt size, leaving what
/// looks like a single dot rather than a page indicator.
struct PageDotsView: View {
    let count: Int
    let selectedIndex: Int

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<count, id: \.self) { index in
                Circle()
                    .fill(index == selectedIndex ? Color.primary : Color.primary.opacity(0.25))
                    .frame(width: 5, height: 5)
            }
        }
        .accessibilityHidden(true)
    }
}
