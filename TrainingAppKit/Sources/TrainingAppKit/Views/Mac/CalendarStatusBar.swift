#if os(macOS)
import SwiftUI

/// The bar below the calendar that says what is going on: a download from iCloud, an upload from the
/// iPhone, and what last went wrong.
///
/// Always there, and always as high: a notice that came and went would resize the calendar each time.
struct CalendarStatusBar: View {
    let isDownloading: Bool
    /// The workouts received so far while an upload is coming in; `nil` when none is.
    let receiving: Int?
    let errorMessage: String?

    private static let height: CGFloat = 28
    private static let downloadText = "Downloading from iCloud… The first time can take many minutes."

    var body: some View {
        HStack(spacing: 16) {
            if let receiving {
                ReceivingView(count: receiving)
            }
            if isDownloading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(Self.downloadText)
                }
                .accessibilityElement(children: .combine)
                .help(Self.downloadText)
            }
            if let errorMessage {
                Label {
                    Text(errorMessage)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                }
                // One line: the whole message on hovering.
                .help(errorMessage)
            }
            Spacer(minLength: 0)
        }
        .font(.callout)
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(height: Self.height)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }
}
#endif
