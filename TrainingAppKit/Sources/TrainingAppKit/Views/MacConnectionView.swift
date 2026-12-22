import SwiftUI

/// More ▸ Mac (MAC-102, MAC-103): pairing with the Mac app, and how the completed
/// workouts get there.
struct MacConnectionView: View {
    @Bindable var viewModel: MacUploadViewModel
    @State private var code = ""
    @State private var confirmsForgetting = false

    var body: some View {
        List {
            if viewModel.isPaired {
                paired
            } else {
                pairing
            }
        }
        .navigationTitle(MoreRoute.mac.title)
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
    }

    @ViewBuilder private var pairing: some View {
        Section {
            TextField("Pairing Code", text: $code)
                .appFont(.body.monospaced())
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.characters)
                #endif
            Button("Pair") {
                Task {
                    if await viewModel.pair(code: code) { code = "" }
                }
            }
            .disabled(code.isEmpty || viewModel.isBusy)
        } footer: {
            Text("Open Training on your Mac, click the iPhone button above the calendar and type the code shown there. Both devices must be on the same network.")
        }
        MacUploadStatusSection(status: viewModel.status)
    }

    @ViewBuilder private var paired: some View {
        Section {
            Toggle("Upload Without Asking", isOn: $viewModel.uploadsWithoutAsking)
            Button("Upload Now") { Task { await viewModel.upload() } }
                .disabled(viewModel.isBusy)
        } footer: {
            Text("Completed workouts go straight from this iPhone to your Mac over your network, never through iCloud. Training on the Mac must be open, and this app stays open until the upload is done. The first upload sends your whole history.")
        }
        MacUploadStatusSection(status: viewModel.status)
        if let download = viewModel.availableMaps {
            Section {
                Button("Download Maps") { Task { await viewModel.downloadMaps() } }
                    .disabled(viewModel.isBusy)
            } footer: {
                Text("Your Mac has \(download.description) of the places you train that this iPhone lacks.")
            }
        }
        Section {
            Button("Forget This Mac", role: .destructive) { confirmsForgetting = true }
                .disabled(viewModel.isBusy)
                .confirmationDialog("Forget This Mac?", isPresented: $confirmsForgetting, titleVisibility: .visible) {
                    Button("Forget", role: .destructive) { viewModel.forget() }
                } message: {
                    Text("The workouts already on the Mac stay there.")
                }
        }
    }
}
