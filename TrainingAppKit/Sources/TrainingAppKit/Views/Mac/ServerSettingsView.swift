#if os(macOS)
import AppKit
import SwiftUI

/// The app's Settings window: the switch for the server Claude reads the training data from, its state and port, and
/// the token clients send (KIT-18).
public struct ServerSettingsView: View {
    private let session: PlanningSession

    public init(session: PlanningSession) {
        self.session = session
    }

    public var body: some View {
        if let server = session.server {
            ServerSettingsForm(server: server)
        } else {
            Text("The server is not available here.")
                .padding()
        }
    }
}

private struct ServerSettingsForm: View {
    let server: TrainingServer

    @State private var token = ""
    @State private var showsToken = false
    @State private var asksConsent = false
    @State private var asksNewToken = false
    @State private var tokenError: String?

    var body: some View {
        Form {
            Section {
                Toggle("Let Claude read my training data", isOn: isOn)
                LabeledContent("Status") { status }
                if server.isEnabled, case .failed = server.state {
                    Button("Try Again") {
                        Task { await server.setEnabled(true) }
                    }
                }
            } footer: {
                Text("Claude connects through this app, on this Mac only, so the app has to be open.")
                    .foregroundStyle(.secondary)
            }
            if server.isEnabled {
                tokenSection
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .task(id: server.isEnabled) { loadToken() }
        .confirmationDialog("Let Claude read your training data?", isPresented: $asksConsent) {
            Button("Switch On") {
                Task { await server.setEnabled(true) }
            }
        } message: {
            Text(
                "Anything that has the token can read your training and health data while the server is on. "
                    + "What Claude reads is sent from this Mac to the service that runs it."
            )
        }
        .confirmationDialog("Make a new token?", isPresented: $asksNewToken) {
            Button("New Token", role: .destructive) {
                Task { await newToken() }
            }
        } message: {
            Text("Connected clients are disconnected, and each needs the new token before it can connect again.")
        }
    }

    private var isOn: Binding<Bool> {
        Binding {
            server.isEnabled
        } set: { isOn in
            if isOn, server.needsConsent {
                asksConsent = true
            } else {
                Task { await server.setEnabled(isOn) }
            }
        }
    }

    @ViewBuilder private var status: some View {
        switch server.state {
        case .off where server.isEnabled: Text("Starts once Training has opened its data")
        case .off: Text("Off")
        case .running(let port): Text("On, at 127.0.0.1 port \(String(port))")
        case .failed(let message): Label(message, systemImage: "exclamationmark.triangle")
        }
    }

    private var tokenSection: some View {
        Section {
            LabeledContent("Token") {
                Text(showsToken ? token : String(repeating: "•", count: 12))
                    .monospaced()
                    .textSelection(.enabled)
                    .accessibilityLabel(showsToken ? token : "Hidden")
            }
            HStack {
                Button(showsToken ? "Hide" : "Show") { showsToken.toggle() }
                Button("Copy") { copy(token) }
                Spacer()
                Button("New Token…") { asksNewToken = true }
            }
            .disabled(token.isEmpty)
            if let tokenError {
                Label(tokenError, systemImage: "exclamationmark.triangle")
            }
        }
    }

    /// Reads the token once the server is on, which makes it on first use.
    private func loadToken() {
        guard server.isEnabled else {
            token = ""
            showsToken = false
            return
        }
        do {
            token = try server.token()
            tokenError = nil
        } catch {
            tokenError = error.localizedDescription
        }
    }

    private func newToken() async {
        do {
            token = try await server.regenerateToken()
            tokenError = nil
        } catch {
            tokenError = error.localizedDescription
        }
    }

    private func copy(_ token: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(token, forType: .string)
        // Asks clipboard histories not to keep it (nspasteboard.org).
        pasteboard.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
    }
}
#endif
