import SwiftUI

/// A thin bar filled to `fraction` of its width: how much of a plan is done on the form card (IOS-104) and how far the
/// current plan has come on the Dashboard (IOS-110). Decorative; the figures beside it say it in words.
struct ProgressBarView: View {
    /// From 0 to 1; `nil` is an empty track.
    let fraction: Double?

    private static let height: CGFloat = 4

    var body: some View {
        Capsule()
            .fill(Color.primary.opacity(0.18))
            .frame(height: Self.height)
            .overlay(alignment: .leading) {
                GeometryReader { geometry in
                    Capsule()
                        .fill(Color.primary.opacity(0.9))
                        .frame(width: geometry.size.width * (fraction ?? 0))
                }
            }
    }
}
