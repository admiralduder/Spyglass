import SwiftUI

struct CamerasView: View {
    @Environment(FrigateClient.self) private var client
    @State private var error: String?

    private let columns = [GridItem(.adaptive(minimum: 260), spacing: 12)]

    var body: some View {
        NavigationStack {
            Group {
                if !client.settings.isConfigured {
                    ContentUnavailableView("No Server", systemImage: "server.rack",
                                           description: Text("Add your Frigate server in Settings."))
                } else if let config = client.config {
                    if config.cameraNames.isEmpty {
                        ContentUnavailableView("No Cameras", systemImage: "video.slash")
                    } else {
                        ScrollView {
                            LazyVGrid(columns: columns, spacing: 12) {
                                ForEach(client.cameraNames, id: \.self) { name in
                                    NavigationLink(value: name) {
                                        CameraTile(name: name)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding()
                        }
                    }
                } else if let error {
                    ContentUnavailableView {
                        Label("Can't Connect", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(error)
                    } actions: {
                        Button("Try Again") { Task { await load() } }
                    }
                } else {
                    ProgressView("Connecting…")
                }
            }
            .appBackground()
            .navigationTitle("Cameras")
            .navigationDestination(for: String.self) { name in
                let ratio = client.config?.aspectRatio(for: name) ?? 16 / 9
                if client.config?.isRecording(name) == true {
                    TimelineCameraView(name: name, aspectRatio: ratio)
                } else {
                    LiveCameraView(name: name, aspectRatio: ratio)
                }
            }
            .navigationDestination(for: FrigateEvent.self) { EventDetailView(event: $0) }
            .refreshable { await load() }
            .task(id: client.settings.serverURL) {
                if client.config == nil { await load() }
            }
        }
    }

    private func load() async {
        guard client.settings.isConfigured else { return }
        do {
            try await client.loadConfig()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct CameraTile: View {
    @Environment(FrigateClient.self) private var client
    let name: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Every tile is 16:9, whatever the camera's shape; the picture is cropped to
            // fill it. A fixed size also keeps the list from jumping while pictures load.
            Color.black
                .aspectRatio(16 / 9, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .overlay {
                    RemoteImage(makeURL: { try client.latestFrameURL(camera: name, height: 360) },
                                refreshInterval: .seconds(10), contentMode: .fill,
                                cacheKey: "tile:\(name)")
                }
                .overlay(alignment: .topLeading) {
                    if client.isOffline(name) {
                        LiveBadge(isOffline: true).padding(8)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 10))
            HStack(spacing: 6) {
                Text(name.prettyName)
                    .font(.subheadline.weight(.semibold))
                if client.config?.isRecording(name) == true {
                    Circle()
                        .fill(.red)
                        .frame(width: 4, height: 4)
                        .accessibilityLabel("Recording")
                }
            }
        }
    }
}

/// "LIVE" in red while video is streaming, gray while it's connecting or stalled,
/// or "OFFLINE" in gray when the camera isn't sending video.
struct LiveBadge: View {
    let isOffline: Bool
    var isStreaming = true

    private var isRed: Bool { !isOffline && isStreaming }

    var body: some View {
        Label(isOffline ? "OFFLINE" : "LIVE",
              systemImage: isOffline ? "video.slash.fill" : "dot.radiowaves.left.and.right")
            .font(.caption.bold())
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(isRed ? Color.red : Color.black.opacity(0.55), in: Capsule())
            .foregroundStyle(.white)
    }
}

/// Camera screen for cameras that don't record: live video on top with the same
/// controls bar as recorded cameras, then recent events (if any). On a wide screen
/// the events sit beside the video instead.
struct LiveCameraView: View {
    @Environment(FrigateClient.self) private var client
    let name: String
    let aspectRatio: CGFloat
    @State private var stream: LiveStream?
    @State private var hasEvents = false
    @State private var showFullScreen = false
    @State private var feed: EventFeed?
    @State private var zoom = ZoomModel()

    var body: some View {
        // Recent events sit beside the video on a wide screen, like the iPhone Duo open.
        VideoLayout(showsRest: hasEvents) {
            if let stream {
                video(stream)
                    .overlay(alignment: .bottomTrailing) {
                        FullScreenButton { showFullScreen = true }.padding(10)
                    }
                LiveControlBar(stream: stream, isOffline: client.isOffline(name))
                    .glassCard(cornerRadius: 22, tint: .barTint)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
        } rest: {
            ScrollView {
                // Only shown when this camera has events (detection may be turned off).
                if hasEvents, let feed {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Recent Events").font(.headline)
                        EventList(feed: feed)
                    }
                    .padding()
                }
            }
            .refreshable {
                hasEvents = (try? await client.anyEvents(camera: name)) ?? hasEvents
                await feed?.reload(using: client)
            }
        }
        .appBackground()
        .navigationTitle(name.prettyName)
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if feed == nil { feed = EventFeed(camera: name, limit: 20, pages: false) }
            hasEvents = (try? await client.anyEvents(camera: name)) ?? false
        }
        .onAppear {
            if stream == nil { stream = LiveStream(camera: name, client: client) }
            stream?.start()
        }
        // Full screen covers this view; keep streaming until actually leaving the camera.
        .onDisappear { if !showFullScreen { stream?.stop() } }
        // A camera coming back online gets another try at live video.
        .onChange(of: client.isOffline(name)) { _, offline in
            if !offline, stream?.state == .failed { stream?.retry() }
        }
        .keepsScreenOn(stream?.state == .playing)
        .fullScreenOnLandscape($showFullScreen, isEnabled: stream != nil)
        .fullScreenCover(isPresented: $showFullScreen) {
            if let stream {
                FullScreenCamera {
                    video(stream, fullScreen: true)
                } controls: {
                    LiveControlBar(stream: stream, isOffline: client.isOffline(name))
                        .glassCard(cornerRadius: 22, tint: .barTint)
                        .frame(maxWidth: 560)
                }
            }
        }
    }

    /// On the camera screen the video is 16:9, cropped to fill; drag it to see the
    /// cropped parts. Full screen shows the whole picture in the camera's own shape.
    @ViewBuilder private func video(_ stream: LiveStream, fullScreen: Bool = false) -> some View {
        if fullScreen {
            LiveVideoView(stream: stream)
                .pinchToZoom()
                .aspectRatio(aspectRatio, contentMode: .fit)
                .frame(maxWidth: .infinity)
        } else {
            Color.black
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    LiveVideoView(stream: stream)
                        .aspectRatio(aspectRatio, contentMode: .fill)
                        .pinchToZoom()
                }
                .zoomViewport(zoom)
                .frame(maxWidth: .infinity)
        }
    }
}
