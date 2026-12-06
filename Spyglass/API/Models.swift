import Foundation

/// Subset of `GET /api/config` that the app needs.
struct FrigateConfig: Decodable {
    let cameras: [String: CameraConfig]

    struct CameraConfig: Decodable {
        let enabled: Bool?
        let detect: Detect?
        let record: Record?
        let live: Live?

        struct Live: Decodable {
            /// Display name → go2rtc stream name.
            let streams: [String: String]?
        }

        struct Detect: Decodable {
            let width: Int?
            let height: Int?
        }

        struct Record: Decodable {
            /// Whether it's recording right now (can be switched off from Frigate or an automation).
            let enabled: Bool?
            /// Whether recording is turned on in the config file.
            let enabledInConfig: Bool?

            enum CodingKeys: String, CodingKey {
                case enabled
                case enabledInConfig = "enabled_in_config"
            }
        }
    }

    /// Whether the camera keeps recordings, so it gets a timeline. Uses the config
    /// file's setting, so a camera with recording switched off for now still shows
    /// what it saved before.
    func isRecording(_ camera: String) -> Bool {
        let record = cameras[camera]?.record
        return record?.enabledInConfig ?? record?.enabled ?? false
    }

    /// The go2rtc stream used for live video. Defaults to the camera's own name.
    func liveStreamName(for camera: String) -> String {
        let streams = cameras[camera]?.live?.streams ?? [:]
        return streams.sorted { $0.key < $1.key }.first?.value ?? camera
    }

    /// Camera names sorted alphabetically, skipping disabled cameras.
    var cameraNames: [String] {
        cameras
            .filter { $0.value.enabled ?? true }
            .map(\.key)
            .sorted()
    }

    func aspectRatio(for camera: String) -> CGFloat {
        guard let d = cameras[camera]?.detect, let w = d.width, let h = d.height, h > 0 else {
            return 16.0 / 9.0
        }
        return CGFloat(w) / CGFloat(h)
    }
}

/// An item from `GET /api/events`.
struct FrigateEvent: Decodable, Identifiable, Hashable {
    let id: String
    let camera: String
    let label: String
    let startTime: Double
    let endTime: Double?
    let hasClip: Bool
    let hasSnapshot: Bool
    let zones: [String]
    let topScore: Double?
    let data: EventData?

    struct EventData: Decodable, Hashable {
        let score: Double?
        let topScore: Double?

        enum CodingKeys: String, CodingKey {
            case score
            case topScore = "top_score"
        }
    }

    enum CodingKeys: String, CodingKey {
        case id, camera, label, zones, data
        case startTime = "start_time"
        case endTime = "end_time"
        case hasClip = "has_clip"
        case hasSnapshot = "has_snapshot"
        case topScore = "top_score"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        camera = try c.decode(String.self, forKey: .camera)
        label = try c.decode(String.self, forKey: .label)
        startTime = try c.decode(Double.self, forKey: .startTime)
        endTime = try c.decodeIfPresent(Double.self, forKey: .endTime)
        hasClip = try c.decodeIfPresent(Bool.self, forKey: .hasClip) ?? false
        hasSnapshot = try c.decodeIfPresent(Bool.self, forKey: .hasSnapshot) ?? false
        zones = try c.decodeIfPresent([String].self, forKey: .zones) ?? []
        topScore = try c.decodeIfPresent(Double.self, forKey: .topScore)
        data = try? c.decodeIfPresent(EventData.self, forKey: .data)
    }

    var startDate: Date { Date(timeIntervalSince1970: startTime) }
    var endDate: Date? { endTime.map { Date(timeIntervalSince1970: $0) } }
    var isInProgress: Bool { endTime == nil }

    /// Best available confidence score, 0...1.
    var score: Double? { data?.topScore ?? topScore ?? data?.score }

    var duration: TimeInterval? {
        guard let endTime else { return nil }
        return endTime - startTime
    }
}

extension String {
    /// "front_door" -> "Front Door"
    var prettyName: String {
        replacingOccurrences(of: "_", with: " ").capitalized
    }
}

/// Frigate makes a separate event for each object it tracks, so a person and a car seen
/// together are two events. Events on one camera whose times overlap are grouped and
/// shown as one row, with a tag for each type.
struct EventGroup: Identifiable, Hashable {
    /// Oldest first; never empty.
    let events: [FrigateEvent]

    /// The event the row shows and opens: the one that started first.
    var primary: FrigateEvent { events[0] }
    var id: String { primary.id }
    var camera: String { primary.camera }
    var startTime: Double { primary.startTime }
    var startDate: Date { primary.startDate }
    /// Nil while any of its events is still going.
    var endTime: Double? {
        events.contains(where: \.isInProgress) ? nil : events.compactMap(\.endTime).max()
    }
    var isInProgress: Bool { endTime == nil }
    var duration: TimeInterval? { endTime.map { $0 - startTime } }

    /// Each type once, in the order they appeared.
    var labels: [String] { events.map(\.label).uniqued() }
    var zones: [String] { events.flatMap(\.zones).uniqued() }
    /// The best score, when every event is the same type.
    var score: Double? { labels.count == 1 ? events.compactMap(\.score).max() : nil }

    func contains(_ t: Double, now: Double) -> Bool {
        t >= startTime - 3 && t <= (endTime ?? now)
    }

    /// Groups events whose times overlap on the same camera. Newest group first.
    static func group(_ events: [FrigateEvent]) -> [EventGroup] {
        var groups: [EventGroup] = []
        for (_, cameraEvents) in Dictionary(grouping: events, by: \.camera) {
            var current: [FrigateEvent] = []
            var currentEnd = -Double.infinity
            for event in cameraEvents.sorted(by: { $0.startTime < $1.startTime }) {
                if !current.isEmpty && event.startTime > currentEnd {
                    groups.append(EventGroup(events: current))
                    current = []
                    currentEnd = -.infinity
                }
                current.append(event)
                currentEnd = max(currentEnd, event.endTime ?? .infinity)
            }
            if !current.isEmpty { groups.append(EventGroup(events: current)) }
        }
        return groups.sorted { $0.startTime > $1.startTime }
    }
}

extension Array where Element: Hashable {
    /// The elements in order, without repeats.
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
