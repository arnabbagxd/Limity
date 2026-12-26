import Foundation

/// Anonymous usage statistics, sent to PostHog. Nothing is sent before setup, where the first page says
/// so, or after someone turns it off in Settings.
/// Never add readings, account details, error messages or the names of tools people add by hand.
@MainActor final class Usage {
    enum Event: Equatable {
        case installed
        case updated(from: String)
        /// Once a day, however long the app stays open
        case active
        case opened(Place)
        case connected(Service)
        case disconnected(Service)

        enum Place: String { case popover = "pop-up", window }

        var name: String {
            switch self {
            case .installed: "limity_installed"
            case .updated: "limity_updated"
            case .active: "limity_active"
            case .opened: "limity_opened"
            case .connected: "limity_tool_connected"
            case .disconnected: "limity_tool_disconnected"
            }
        }

        var details: [String: String] {
            switch self {
            case .installed, .active: [:]
            case .updated(let old): ["previous_version": old]
            case .opened(let place): ["place": place.rawValue]
            case .connected(let service), .disconnected(let service): ["tool": service.short]
            }
        }
    }

    /// Sends one prepared event. Tests replace it.
    typealias Send = @Sendable (Data) async -> Void

    private let prefs: Prefs
    private let connections: Connections
    private let key: String?
    private let version: String?
    private let homebrew: Bool
    private let send: Send

    /// Written into the app by `build-app.sh`. Without it, as in tests and sample data, nothing is sent.
    static var builtInKey: String? { (Bundle.main.infoDictionary?["LimityUsageKey"] as? String).flatMap { $0.isEmpty ? nil : $0 } }

    init(_ prefs: Prefs, connections: Connections, key: String? = Usage.builtInKey, version: String? = Updates.running,
         homebrew: Bool = Homebrew.owns(Bundle.main.bundleURL), send: @escaping Send = Usage.post) {
        self.prefs = prefs; self.connections = connections; self.key = key; self.version = version
        self.homebrew = homebrew; self.send = send
    }

    private var allowed: Bool { prefs.shareUsage && (prefs.toldAboutUsage || prefs.welcomed) }

    func record(_ event: Event, now: Date = Date()) {
        guard allowed, let key, let version, let body = body(event, key: key, version: version, now: now) else { return }
        Task { [send] in await send(body) }
    }

    /// When the app opens, every hour, and as soon as setup starts.
    func checkIn(now: Date = Date()) {
        guard allowed, key != nil, let version else { return }
        if let last = prefs.usageVersion {
            if last != version { record(.updated(from: last), now: now) }
        } else if prefs.welcomed {
            // Already set up before usage was counted
            record(.updated(from: "2.2 or earlier"), now: now)
        } else { record(.installed, now: now) }
        if prefs.usageVersion != version { prefs.usageVersion = version }
        if let last = prefs.usageDay, Calendar.current.isDate(last, inSameDayAs: now) { return }
        prefs.usageDay = now
        record(.active, now: now)
    }

    private func body(_ event: Event, key: String, version: String, now: Date) -> Data? {
        let system = ProcessInfo.processInfo.operatingSystemVersion
        var properties: [String: Any] = [
            "app_version": version,
            "macos_version": "\(system.majorVersion).\(system.minorVersion)",
            "homebrew": homebrew,
            "tools": connections.services.map(\.short).sorted(),
            "tool_count": connections.services.count,
            "added_by_hand": prefs.byHand.count,
            // No profile, no place, and no address of the Mac it came from
            "$process_person_profile": false,
            "$geoip_disable": true,
            "$ip": "0.0.0.0",
            "$lib": "limity-mac",
        ]
        properties.merge(event.details) { $1 }
        return try? JSONSerialization.data(withJSONObject: [
            "api_key": key, "event": event.name, "distinct_id": prefs.usageID,
            "timestamp": now.formatted(.iso8601), "properties": properties,
        ] as [String: Any])
    }

    /// One try. A lost event doesn't matter, and must never get in the way of the app.
    nonisolated static func post(_ body: Data) async {
        let setup = URLSessionConfiguration.ephemeral
        setup.httpAdditionalHeaders = ["User-Agent": "Limity", "Accept-Language": "en"]
        setup.timeoutIntervalForRequest = 20
        let session = URLSession(configuration: setup)
        defer { session.finishTasksAndInvalidate() }
        var request = URLRequest(url: URL(string: "https://us.i.posthog.com/i/v0/e/")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        _ = try? await session.data(for: request)
    }
}
