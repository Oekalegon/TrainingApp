#if os(macOS)
import SwiftUI

/// The bar below the calendar that says what is going on: a download from iCloud, an upload from the
/// iPhone, the map blocks being built (MVP4-106), and what last went wrong.
///
/// Always there, and always as high: a notice that came and went would resize the calendar each time.
struct CalendarStatusBar: View {
    let isDownloading: Bool
    /// The workouts received so far while an upload is coming in; `nil` when none is.
    let receiving: Int?
    let errorMessage: String?
    /// The map blocks being built (MVP4-106).
    var maps = MacMapsModel.Status.idle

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
            if case .building(let count, let progress) = maps {
                MapBuildingView(count: count, progress: progress)
            }
            if case .failed(let message) = maps {
                warning(message)
            }
            if let errorMessage {
                warning(errorMessage)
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

    private func warning(_ message: String) -> some View {
        Label {
            Text(message)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
        }
        // One line: the whole message on hovering.
        .help(message)
    }
}

/// The map blocks being built (MVP4-106), in the status bar.
struct MapBuildingView: View {
    let count: Int
    let progress: MapBuildProgress

    private var text: String {
        let blocks = count == 1 ? "1 map block" : "\(count) map blocks"
        switch progress.phase {
        case .downloading:
            return "Downloading OpenStreetMap data for \(blocks)…"
        case .building:
            let done = progress.fraction.map { " \(Int(($0 * 100).rounded()))%" } ?? ""
            return "Building \(blocks)…\(done)"
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(text)
        }
        .accessibilityElement(children: .combine)
        .help("Maps of the places you train, for the iPhone.")
    }
}
#endif
