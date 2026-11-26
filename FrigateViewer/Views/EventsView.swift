import SwiftUI

struct EventsView: View {
    @Environment(FrigateClient.self) private var client
    @State private var camera: String?
    @State private var label: String?
    @State private var labels: [String] = []

    var body: some View {
        NavigationStack {
            Group {
                if client.settings.isConfigured {
                    // A new list (and feed) whenever the filters or server change.
                    AllEventsList(camera: camera, label: label)
                        .id("\(camera ?? "*")|\(label ?? "*")|\(client.settings.serverURL)")
                } else {
                    ContentUnavailableView("No Server", systemImage: "server.rack",
                                           description: Text("Add your Frigate server in Settings."))
                }
            }
            .navigationTitle("Events")
            .navigationDestination(for: FrigateEvent.self) { EventDetailView(event: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { filterMenu }
            }
            .task(id: client.settings.serverURL) {
                guard client.settings.isConfigured else { return }
                if client.config == nil { _ = try? await client.loadConfig() }
                labels = (try? await client.labels()) ?? []
            }
        }
    }

    private var filterMenu: some View {
        Menu {
            Picker("Camera", selection: $camera) {
                Text("All Cameras").tag(String?.none)
                ForEach(client.cameraNames, id: \.self) {
                    Text($0.prettyName).tag(String?.some($0))
                }
            }
            Picker("Object", selection: $label) {
                Text("All Objects").tag(String?.none)
                ForEach(labels, id: \.self) {
                    Text($0.prettyName).tag(String?.some($0))
                }
            }
        } label: {
            Image(systemName: camera == nil && label == nil
                  ? "line.3.horizontal.decrease.circle"
                  : "line.3.horizontal.decrease.circle.fill")
        }
    }
}

/// The Events tab's list. Pull down to reload.
private struct AllEventsList: View {
    @Environment(FrigateClient.self) private var client
    @State private var feed: EventFeed

    init(camera: String?, label: String?) {
        _feed = State(initialValue: EventFeed(camera: camera, label: label, limit: 50))
    }

    var body: some View {
        ScrollView {
            EventList(feed: feed).padding()
        }
        .refreshable { await feed.reload(using: client) }
    }
}

/// Loads a list of events, a page at a time. The screen showing it owns it,
/// so pulling down on that screen's scroll view can reload it.
@MainActor @Observable
final class EventFeed {
    let camera: String?
    let label: String?
    let limit: Int
    /// Loads older pages as you scroll to the end.
    let pages: Bool

    private(set) var events: [FrigateEvent] = []
    private(set) var loaded = false
    private(set) var error: String?
    @ObservationIgnored private var canLoadMore = true

    init(camera: String? = nil, label: String? = nil, limit: Int = 50, pages: Bool = true) {
        self.camera = camera
        self.label = label
        self.limit = limit
        self.pages = pages
    }

    func reload(using client: FrigateClient) async {
        do {
            let page = try await client.events(camera: camera, label: label, limit: limit)
            events = page
            canLoadMore = page.count == limit
            error = nil
        } catch is CancellationError {
            return
        } catch {
            self.error = error.localizedDescription
        }
        loaded = true
    }

    func loadMore(using client: FrigateClient) async {
        guard pages, canLoadMore, let last = events.last else { return }
        canLoadMore = false
        if let page = try? await client.events(camera: camera, label: label, before: last.startTime, limit: limit) {
            let known = Set(events.map(\.id))
            events += page.filter { !known.contains($0.id) }
            canLoadMore = page.count == limit
        }
    }
}

/// The rows of an `EventFeed`. Used by the Events tab and under each live camera;
/// put `.refreshable { await feed.reload(using: client) }` on the scroll view around it.
struct EventList: View {
    @Environment(FrigateClient.self) private var client
    let feed: EventFeed

    var body: some View {
        LazyVStack(spacing: 10) {
            if let error = feed.error, feed.events.isEmpty {
                Text(error).foregroundStyle(.secondary).padding()
                Button("Try Again") { Task { await feed.reload(using: client) } }
            } else if feed.loaded && feed.events.isEmpty {
                Text("No events").foregroundStyle(.secondary).padding()
            }
            ForEach(feed.events) { event in
                NavigationLink(value: event) {
                    EventRow(event: event, showCamera: feed.camera == nil)
                }
                .buttonStyle(.plain)
                .onAppear {
                    if event.id == feed.events.last?.id { Task { await feed.loadMore(using: client) } }
                }
            }
            if !feed.loaded { ProgressView().padding() }
        }
        .task { if !feed.loaded { await feed.reload(using: client) } }
    }
}

struct EventRow: View {
    @Environment(FrigateClient.self) private var client
    let event: FrigateEvent
    var showCamera = true

    var body: some View {
        HStack(spacing: 12) {
            RemoteImage(makeURL: { try client.thumbnailURL(event: event) }, contentMode: .fill)
                .frame(width: 96, height: 72)
                .background(Color.secondary.opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Image(systemName: LabelIcon.symbol(for: event.label)).font(.caption)
                    Text(event.label.prettyName).font(.subheadline.weight(.semibold))
                    if let score = event.score {
                        Text(score, format: .percent.precision(.fractionLength(0)))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if event.isInProgress {
                        Text("LIVE").font(.caption2.bold())
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(.red, in: Capsule()).foregroundStyle(.white)
                    }
                }
                if showCamera {
                    Text(event.camera.prettyName).font(.subheadline).foregroundStyle(.secondary)
                }
                Text(event.startDate, format: .dateTime.month(.abbreviated).day().hour().minute())
                    .font(.caption).foregroundStyle(.secondary)
                if !event.zones.isEmpty {
                    Text(event.zones.map(\.prettyName).joined(separator: ", "))
                        .font(.caption2).foregroundStyle(.tint)
                }
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").foregroundStyle(.tertiary)
        }
        .padding(8)
        .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
    }
}

enum LabelIcon {
    static func symbol(for label: String) -> String {
        switch label {
        case "person": "figure.walk"
        case "car", "truck", "motorcycle", "bus": "car.fill"
        case "bicycle": "bicycle"
        case "dog", "cat": "pawprint.fill"
        case "bird": "bird.fill"
        case "package": "shippingbox.fill"
        case "face": "face.smiling"
        case "license_plate": "rectangle.and.text.magnifyingglass"
        default: "viewfinder"
        }
    }
}
