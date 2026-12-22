#if os(macOS)
import SwiftUI

/// The bar below the calendar that says what is going on: a download from iCloud, an upload from the
/// iPhone, the map blocks being built (MVP4-106), their heights being made (IOS-165), and what last went wrong.
///
/// Always there, and always as high: a notice that came and went would resize the calendar each time.
struct CalendarStatusBar: View {
    let isDownloading: Bool
    /// The workouts received so far while an upload is coming in; `nil` when none is.
    let receiving: Int?
    var sentMapBlocks = 0
    let errorMessage: String?
    /// The map blocks being built (MVP4-106).
    var maps = MacMapsModel.Status.idle
    /// The heights of the blocks being made (IOS-165); `nil` while none are.
    var heights: HeightsProgress?

    private static let height: CGFloat = 28
    private static let downloadText = "Downloading from iCloud… The first time can take many minutes."

    var body: some View {
        HStack(spacing: 16) {
            if let receiving {
                ReceivingView(count: receiving, sentMapBlocks: sentMapBlocks)
            }
            if isDownloading {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text(Self.downloadText)
                }
                .accessibilityElement(children: .combine)
                .help(Self.downloadText)
            }
            if case .building(let batch, let progress) = maps {
                MapBuildingView(batch: batch, progress: progress)
            }
            if let heights {
                HeightsProgressView(progress: heights)
            }
            if case .paused(let message) = maps {
                Label(message, systemImage: "pause.circle")
                    .foregroundStyle(.secondary)
                    .help(message)
            }
            if case .failed(let message) = maps {
                warning(message)
            }
            if let errorMessage {
                warning(errorMessage)
            }
            Spacer(minLength: 0)
        }
        .appFont(.callout)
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

/// The map blocks being built (MVP4-106), in the status bar: a bar that fills as the phase goes on, since a download
/// of several gigabytes can take hours; a spinner while how far it is isn't known yet.
struct MapBuildingView: View {
    let batch: MapBuildBatch
    let progress: MapBuildProgress
    /// Wide enough to see it move at 1%, narrow enough to leave room for the text and other notices.
    private static let barWidth: CGFloat = 120

    private var text: String {
        let done = progress.fraction.map { " \(Int(($0 * 100).rounded()))%" } ?? ""
        switch progress.phase {
        case .downloading: return "Downloading OpenStreetMap data for \(batch.text)…\(done)\(batch.failedText)"
        case .building: return "Building \(batch.text)…\(done)\(batch.failedText)"
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            if let fraction = progress.fraction {
                ProgressView(value: min(max(fraction, 0), 1))
                    .progressViewStyle(.linear)
                    .controlSize(.small)
                    .frame(width: Self.barWidth)
                    // The text says the percentage already; VoiceOver would read it twice.
                    .accessibilityHidden(true)
            } else {
                ProgressView().controlSize(.small)
            }
            Text(text)
        }
        .accessibilityElement(children: .combine)
        .help("Maps of the places you train, for the iPhone.")
    }
}
/// The heights of the blocks being made (IOS-165), in the status bar: a bar that fills as the blocks get their grids.
struct HeightsProgressView: View {
    let progress: HeightsProgress
    private static let barWidth: CGFloat = 120

    var body: some View {
        HStack(spacing: 8) {
            ProgressView(value: progress.fraction)
                .progressViewStyle(.linear)
                .controlSize(.small)
                .frame(width: Self.barWidth)
                // The text says how far it is already.
                .accessibilityHidden(true)
            Text(progress.text)
        }
        .accessibilityElement(children: .combine)
        .help("Heights of the land from the Copernicus DEM, for the hill shading and contour lines of the maps.")
    }
}
#endif
