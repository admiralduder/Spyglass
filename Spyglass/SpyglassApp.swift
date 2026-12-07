import SwiftUI

@main
struct SpyglassApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var client = FrigateClient(settings: ServerSettings())

    private var colorScheme: ColorScheme? {
        switch client.settings.appearance {
        case .auto: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(client)
                .preferredColorScheme(colorScheme)
        }
    }
}

struct RootView: View {
    @Environment(FrigateClient.self) private var client
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @State private var tab = 0

    var body: some View {
        TabView(selection: $tab) {
            CamerasView()
                .tabItem { Image(systemName: "video").accessibilityLabel("Cameras") }
                .tag(0)
            // Only offered when the server actually has events (detection may be turned off).
            if client.hasEvents == true {
                EventsView()
                    .tabItem { Image(systemName: "bell.badge").accessibilityLabel("Events") }
                    .tag(1)
            }
            SettingsView()
                .tabItem { Image(systemName: "gear").accessibilityLabel("Settings") }
                .tag(2)
        }
        // Accent is black in light mode, white in dark mode, everywhere in the app.
        .tint(.primary)
        .statusBarHidden(StatusBar.shared.isHidden)
        .onAppear {
            // Tapping outside a text field closes the keyboard, everywhere in the app.
            DispatchQueue.main.async {
                KeyboardDismisser.shared.install()
                // Folded, the tab bar goes along the bottom instead of down the side.
                VerticalBar.install()
            }
            if !client.settings.isConfigured { tab = 2 }
        }
        .task(id: client.settings.serverURL) {
            guard client.settings.isConfigured else { return }
            _ = try? await client.anyEvents()
        }
        // Keep camera online/offline status current while the app is open.
        .task(id: client.settings.serverURL) {
            guard client.settings.isConfigured else { return }
            while !Task.isCancelled {
                try? await client.refreshCameraStatus()
                try? await Task.sleep(for: .seconds(10))
            }
        }
        // Folding or unfolding the iPhone Duo changes whether the app may turn.
        .onChange(of: horizontalSizeClass == .regular && verticalSizeClass == .regular) {
            Orientation.screenSizeChanged()
            VerticalBar.update()
        }
        .onChange(of: client.hasEvents) { _, has in
            if has != true && tab == 1 { tab = 0 }
        }
    }
}
