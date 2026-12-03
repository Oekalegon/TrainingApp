import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Asks before completed workouts go to the Mac (MAC-103), and shows the upload.
struct MacUploadSheet: View {
    let viewModel: MacUploadViewModel
    let question: MacUploadViewModel.Question

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "desktopcomputer")
                .font(.largeTitle)
                .accessibilityHidden(true)
            Text("Upload to Your Mac?")
                .font(.title2.weight(.semibold))
            Text(question.explanation)
                .multilineTextAlignment(.center)
            if viewModel.status != .idle {
                MacUploadStatusView(status: viewModel.status)
            }
            Spacer(minLength: 0)
            Button {
                Task { await viewModel.upload() }
            } label: {
                Text("Upload").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(viewModel.isBusy)
            Button(viewModel.isUploading ? "Hide" : "Not Now") { viewModel.decline() }
        }
        .padding(24)
        .presentationDetents([.medium])
    }

}

extension MacUploadViewModel.Question {
    /// What an upload would send.
    var explanation: String {
        var parts: [String] = []
        if workouts > 0 { parts.append(workouts == 1 ? "1 new or changed workout" : "\(workouts) new or changed workouts") }
        if removals > 0 { parts.append(removals == 1 ? "the removal of 1 workout" : "the removal of \(removals) workouts") }
        if sendsProfile { parts.append("your athlete profile") }
        return "Send \(parts.formatted(.list(type: .and))) straight to your Mac over your network. Nothing goes through iCloud."
    }
}

/// Puts ``MacUploadSheet`` up while the link has a question, and keeps the screen on during an upload: a
/// locked iPhone suspends the app, which ends the transfer.
struct MacUploadPresentation: ViewModifier {
    let viewModel: MacUploadViewModel?

    func body(content: Content) -> some View {
        content.sheet(item: Binding(
            get: { viewModel?.question },
            // Swiped away: the same as "Not now".
            set: { if $0 == nil, viewModel?.question != nil { viewModel?.decline() } }
        )) { question in
            if let viewModel { MacUploadSheet(viewModel: viewModel, question: question) }
        }
        #if os(iOS)
        .onChange(of: viewModel?.isUploading ?? false) { _, isUploading in
            UIApplication.shared.isIdleTimerDisabled = isUploading
        }
        #endif
    }
}
