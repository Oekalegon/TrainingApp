#if os(macOS)
import AppKit
import SwiftUI

/// The app's Settings window: the switch for the server Claude reads the training data from, its state and port, and
/// the token clients send (KIT-18), and the requests they have made (KIT-23).
public struct ServerSettingsView: View {
    private let session: PlanningSession

    public init(session: PlanningSession) {
        self.session = session
    }

    private var dataFailed: Bool {
        if case .failed = session.state { true } else { false }
    }

    public var body: some View {
        if let server = session.server {
            ServerSettingsForm(server: server, dataFailed: dataFailed)
        } else {
            Text("The server is not available here.")
                .padding()
        }
    }
}

private struct ServerSettingsForm: View {
    let server: TrainingServer
    let dataFailed: Bool

    /// Whether this window is the one in front.
    @Environment(\.appearsActive) private var appearsActive
    @State private var token = ""
    @State private var justCopied = false
    @State private var showsToken = false
    @State private var asksConsent = false
    @State private var asksNewToken = false
    @State private var tokenError: String?
    @State private var showsRequests = false

    var body: some View {
        Form {
            Section {
                Toggle("Let Claude read my training data, draft plans and edit races and courses", isOn: isOn)
                LabeledContent("Status") { status }
                if server.isEnabled, case .failed = server.state {
                    Button("Try Again") {
                        Task { await server.setEnabled(true) }
                    }
                }
            } footer: {
                Text(
                    "Claude connects through this app, on this Mac only, so the app has to be open. "
                        + "What it drafts changes your plan only after you approve it in the main window. "
                        + "Races and courses it adds or changes are saved at once.")
                    .foregroundStyle(.secondary)
            }
            if server.isEnabled {
                tokenSection
            }
            // Also while off, so what was asked can still be read.
            Section {
                Button("Show Requests…") { showsRequests = true }
            } footer: {
                Text("What Claude has asked for. The list stays on this Mac and holds no results.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .task(id: server.isEnabled) { loadToken() }
        .sheet(isPresented: $showsRequests) { ServerRequestsView(server: server) }
        // A shown token is not left on screen once the window is closed or another one is in front.
        .onChange(of: appearsActive) { _, isActive in
            if !isActive { showsToken = false }
        }
        .confirmationDialog("Let Claude read your training data?", isPresented: $asksConsent) {
            Button("Switch On") {
                Task { await server.setEnabled(true) }
            }
        } message: {
            Text(
                "Anything that has the token can read your training and health data while the server is on, and draft "
                    + "changes to your plan for you to approve. It can also add and change races and courses, which are "
                    + "saved without asking you. "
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
        let text = server.statusText(dataFailed: dataFailed)
        if case .failed = server.state {
            Label(text, systemImage: "exclamationmark.triangle")
        } else {
            Text(text)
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
                Button(justCopied ? "Copied" : "Copy") { copy(token) }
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
        justCopied = true
        AccessibilityNotification.Announcement("Token copied").post()
        Task {
            try? await Task.sleep(for: .seconds(2))
            justCopied = false
        }
    }
}
#endif
