import SwiftUI

struct EventsView: View {
    @Environment(FrigateClient.self) private var client
    @State private var camera: String?
    /// Event types to show; empty shows every type.
    @State private var selectedLabels: Set<String> = []
    @State private var labels: [String] = []

    var body: some View {
        NavigationStack {
            Group {
                if client.settings.isConfigured {
                    // A new list (and feed) whenever the filters or server change.
                    AllEventsList(camera: camera, label: labelFilter)
                        .id("\(camera ?? "*")|\(labelFilter ?? "*")|\(client.settings.serverURL)")
                        .safeAreaInset(edge: .top, spacing: 0) {
                            if labels.count > 1 {
                                EventTypeChips(labels: labels, selection: $selectedLabels)
                            }
                        }
                } else {
                    ContentUnavailableView("No Server", systemImage: "server.rack",
                                           description: Text("Add your Frigate server in Settings."))
                }
            }
            .appBackground()
            .navigationTitle("Events")
            .navigationDestination(for: FrigateEvent.self) { EventDetailView(event: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { filterMenu }
            }
            .task(id: client.settings.serverURL) {
                guard client.settings.isConfigured else { return }
                if client.config == nil { _ = try? await client.loadConfig() }
                let found = (try? await client.labels()) ?? []
                labels = found.filter { $0 != TimelineModel.motionLabel }.sorted()
            }
        }
    }

    /// The chosen types for the server, comma separated; nil for every type.
    private var labelFilter: String? {
        selectedLabels.isEmpty ? nil : selectedLabels.sorted().joined(separator: ",")
    }

    private var filterMenu: some View {
        Menu {
            Picker("Camera", selection: $camera) {
                Text("All Cameras").tag(String?.none)
                ForEach(client.cameraNames, id: \.self) {
                    Text($0.prettyName).tag(String?.some($0))
                }
            }
        } label: {
            Image(systemName: camera == nil
                  ? "line.3.horizontal.decrease.circle"
                  : "line.3.horizontal.decrease.circle.fill")
        }
    }
}

/// A row of event type chips above the Events tab's list. Tap types to show
/// only those; tap All to show every type again.
private struct EventTypeChips: View {
    let labels: [String]
    @Binding var selection: Set<String>

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(isOn: selection.isEmpty) { selection = [] } label: {
                    Text("All")
                }
                ForEach(labels, id: \.self) { label in
                    chip(isOn: selection.contains(label)) {
                        if selection.contains(label) { selection.remove(label) } else { selection.insert(label) }
                    } label: {
                        Label(label.prettyName, systemImage: LabelIcon.symbol(for: label))
                    }
                }
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
        // A view background, so it doesn't reach up under the title.
        .background { Color.appBackground }
    }

    private func chip(isOn: Bool, action: @escaping () -> Void,
                      @ViewBuilder label: () -> some View) -> some View {
        Button(action: action) {
            label()
                .font(.subheadline.weight(.semibold))
                .labelStyle(ChipLabelStyle())
                .padding(.horizontal, 12).padding(.vertical, 6)
                .foregroundStyle(isOn ? Color(.systemBackground) : Color.primary)
                .background(isOn ? Color.primary : Color.secondary.opacity(0.18), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct ChipLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) {
            configuration.icon.font(.caption)
            configuration.title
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

    private(set) var events: [FrigateEvent] = [] {
        didSet { groups = EventGroup.group(events) }
    }
    /// Overlapping events merged, one per row.
    private(set) var groups: [EventGroup] = []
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

    /// One column on a phone; more side by side when there's room, like the iPhone Duo open.
    private let columns = [GridItem(.adaptive(minimum: 340), spacing: 10)]

    var body: some View {
        VStack(spacing: 10) {
            if let error = feed.error, feed.groups.isEmpty {
                Text(error).foregroundStyle(.secondary).padding()
                Button("Try Again") { Task { await feed.reload(using: client) } }
            } else if feed.loaded && feed.groups.isEmpty {
                Text("No events").foregroundStyle(.secondary).padding()
            }
            LazyVGrid(columns: columns, spacing: 10) {
                ForEach(feed.groups) { group in
                    NavigationLink(value: group.primary) {
                        EventRow(group: group, showCamera: feed.camera == nil)
                    }
                    .buttonStyle(.plain)
                    .onAppear {
                        if group.id == feed.groups.last?.id { Task { await feed.loadMore(using: client) } }
                    }
                }
            }
            if !feed.loaded { ProgressView().padding() }
        }
        .task { if !feed.loaded { await feed.reload(using: client) } }
    }
}

struct EventRow: View {
    @Environment(FrigateClient.self) private var client
    let group: EventGroup
    var showCamera = true

    private var event: FrigateEvent { group.primary }

    var body: some View {
        HStack(spacing: 12) {
            RemoteImage(makeURL: { try client.thumbnailURL(event: event) }, contentMode: .fill)
                .frame(width: 96, height: 72)
                .background(Color.secondary.opacity(0.15))
                .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    EventTypeTags(labels: group.labels)
                    if let score = group.score {
                        Text(score, format: .percent.precision(.fractionLength(0)))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if group.isInProgress {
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
                if !group.zones.isEmpty {
                    Text(group.zones.map(\.prettyName).joined(separator: ", "))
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

/// One tag per event type: its icon and name in a small capsule.
struct EventTypeTags: View {
    let labels: [String]

    var body: some View {
        HStack(spacing: 4) {
            ForEach(labels, id: \.self) { label in
                tag(label)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.18), in: Capsule())
            }
        }
    }

    private func tag(_ label: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: LabelIcon.symbol(for: label)).font(.caption)
            Text(label.prettyName).font(.subheadline.weight(.semibold))
        }
        .lineLimit(1)
        .fixedSize()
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
