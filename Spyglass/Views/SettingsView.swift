import SwiftUI

struct SettingsView: View {
    @Environment(FrigateClient.self) private var client

    @State private var url = ""
    @State private var username = ""
    @State private var password = ""
    @State private var allowSelfSigned = false
    @State private var status: Status = .idle
    /// Signed in shows the server and a Log Off button; signed out shows the login fields.
    @State private var isSignedIn = false
    @FocusState private var focused: Field?

    enum Field { case url, username, password }

    enum Status: Equatable {
        case idle, testing, ok(String), failed(String)
    }

    var body: some View {
        NavigationStack {
            Form {
                if isSignedIn {
                    signedInSection
                } else {
                    loginSection
                }

                Section {
                    // A plain row with a menu, like the Settings app.
                    Picker("Appearance", selection: Bindable(client.settings).appearance) {
                        ForEach(ServerSettings.Appearance.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.menu)
                }

                if client.settings.isConfigured {
                    Section("Cameras") {
                        NavigationLink("Camera Order") { CameraOrderView() }
                    }
                    Section("Timeline") {
                        NavigationLink("Event Types") { EventTypesView() }
                    }
                    }
            }
            .appBackground(grouped: true)
            .navigationTitle("Settings")
            .scrollDismissesKeyboard(.interactively)
            // For the "Connected to Frigate…" line when the app opens already signed in.
            .task(id: isSignedIn) {
                guard isSignedIn else { return }
                if client.version == nil { _ = try? await client.loadVersion() }
                if client.config == nil { _ = try? await client.loadConfig() }
            }
            .onAppear {
                let s = client.settings
                isSignedIn = s.isConfigured
                url = s.isConfigured ? s.serverURL : s.lastServerURL
                username = s.username
                password = s.password
                allowSelfSigned = s.allowSelfSignedCertificates
            }
        }
    }

    private var signedInSection: some View {
        Section {
            LabeledContent("Server", value: client.settings.serverURL)
            if !client.settings.username.isEmpty {
                LabeledContent("User", value: client.settings.username)
            }
            Button("Log Off", role: .destructive) { logOff() }
                // The accent is white in dark mode; keep this red.
                .foregroundStyle(.red)
        } header: {
            Text("Server")
        } footer: {
            if let version = client.version, let config = client.config {
                Text("Connected to Frigate \(version) · \(config.cameraNames.count) cameras")
            }
        }
    }

    private var loginSection: some View {
        Section {
            TextField("http://192.168.1.10:5000", text: $url)
                .keyboardType(.URL)
                .textContentType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused, equals: .url)
                .submitLabel(.next)
                .onSubmit { focused = .username }
            TextField("Username (optional)", text: $username)
                .textContentType(.username)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($focused, equals: .username)
                .submitLabel(.next)
                .onSubmit { focused = .password }
            SecureField("Password (optional)", text: $password)
                .textContentType(.password)
                .focused($focused, equals: .password)
                .submitLabel(.go)
                .onSubmit { focused = nil; Task { await saveAndTest() } }
            Toggle("Allow self-signed certificate", isOn: $allowSelfSigned)
                // The accent is white in dark mode, which hides the knob; switches use green.
                .tint(.green)
            Button {
                focused = nil
                Task { await saveAndTest() }
            } label: {
                HStack {
                    Text("Save & Connect")
                    Spacer()
                    switch status {
                    case .idle, .ok: EmptyView()
                    case .testing: ProgressView()
                    case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
                    }
                }
            }
            .disabled(url.trimmingCharacters(in: .whitespaces).isEmpty || status == .testing)
        } header: {
            Text("Server")
        } footer: {
            switch status {
            case .failed(let msg): Text(msg).foregroundStyle(.red)
            default: Text("Port 5000 needs no login. Port 8971 needs your Frigate username and password.")
            }
        }
    }

    /// Forgets the password and server so the app stops connecting. The address and
    /// username stay filled in for signing in again.
    private func logOff() {
        let s = client.settings
        client.reset()  // Clears the login cookie while the server is still known.
        s.lastServerURL = s.serverURL
        s.serverURL = ""
        s.password = ""
        password = ""
        status = .idle
        withAnimation { isSignedIn = false }
    }

    private func saveAndTest() async {
        let s = client.settings
        s.serverURL = url.trimmingCharacters(in: .whitespacesAndNewlines)
        s.username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        s.password = password
        s.allowSelfSignedCertificates = allowSelfSigned
        client.reset()

        guard s.isConfigured else {
            status = .failed("That doesn't look like a valid address.")
            return
        }
        status = .testing
        do {
            let version = try await client.loadVersion()
            let cfg = try await client.loadConfig()
            _ = try? await client.anyEvents()
            status = .ok("Connected to Frigate \(version) · \(cfg.cameraNames.count) cameras")
            s.lastServerURL = s.serverURL
            withAnimation { isSignedIn = true }
        } catch {
            status = .failed(error.localizedDescription)
            // Not signed in: don't keep a server the app can't reach.
            client.reset()
            s.serverURL = ""
        }
    }
}
