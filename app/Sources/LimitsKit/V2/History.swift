import Foundation

/// Measured readings over time, kept on this Mac only.
@MainActor final class History {
    /// One row's samples, with the limit they were measured on.
    private struct Track: Codable {
        var window: String
        var reset: Date?
        var samples: [Sample] = []
    }

    /// A little more than the 13 weeks Activity shows
    static let keep: TimeInterval = 92 * 86400
    static let gap: TimeInterval = 30 * 60
    private let file: URL
    private var tracks: [String: Track]

    init(file: URL = URL.applicationSupportDirectory.appending(path: "Limity/history.json")) {
        self.file = file
        guard let data = try? Data(contentsOf: file) else { tracks = [:]; return }
        let saved = try? JSONDecoder().decode([String: Saved<Track>].self, from: data)
        tracks = saved?.compactMapValues(\.value) ?? [:]
        if tracks.count != saved?.count { file.setAsideDamaged() }
    }

    /// Samples since the limit last reset, oldest first.
    func samples(_ id: String) -> [Sample] {
        guard let track = tracks[id] else { return [] }
        return Self.current(track.samples, start: Self.start(track.window, track.reset)).samples
    }

    /// The same, but judged by a newer reading. `began` is set when the limit was refilled part way through its period.
    func current(_ id: String, window: Window) -> (samples: [Sample], began: Date?) {
        guard let track = tracks[id], track.window == window.name else { return ([], nil) }
        let now = Self.current(track.samples, start: Self.start(window.name, window.resetsAt))
        // Refilled since the last sample
        if let last = now.samples.last, window.remaining.share > last.share + Self.noise { return ([], last.at) }
        return now
    }

    /// Everything kept for a row, across periods.
    func all(_ id: String) -> [Sample] { tracks[id]?.samples ?? [] }

    func track(_ id: String) -> (window: String, samples: [Sample])? { tracks[id].map { ($0.window, $0.samples) } }

    /// For an account that was removed, so the next one in its place starts from nothing.
    func forget(_ id: String) {
        if tracks.removeValue(forKey: id) != nil { save() }
    }

    /// Adds a sample for each fresh row when it moved by a point or half an hour has passed.
    func record(_ rows: [ToolRow], now: Date) {
        var changed = false
        for row in rows where row.state == .ok {
            guard let window = row.long ?? row.short, !window.expired(now) else { continue }
            var track = tracks[row.id] ?? Track(window: window.name)
            if track.window != window.name {
                // A reading that lacks its longer limit for once must not mix with the longer limit's samples.
                if window.brief && !Window.brief(track.window) { continue }
                track = Track(window: window.name)
            }
            // Samples from the future mean the clock was wrong; left in, they would block new ones.
            track.samples.removeAll { $0.at > now + 60 || $0.at < now - Self.keep }
            let share = window.remaining.share
            let due = track.samples.last.map {
                abs($0.share - share) >= 0.01 - 1e-9 || now.timeIntervalSince($0.at) >= Self.gap
            } ?? true
            guard due || track.reset != window.resetsAt else { continue }
            track.reset = window.resetsAt
            if due { track.samples.append(Sample(at: now, share: share)) }
            tracks[row.id] = track
            changed = true
        }
        if changed { save() }
    }

    private func save() {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? JSONEncoder().encode(tracks).write(to: file, options: .atomic)
    }

    private static let noise = 0.0005

    private static func start(_ window: String, _ reset: Date?) -> Date? {
        guard let reset, let period = Window.period(window) else { return nil }
        return reset - period
    }

    private static func current(_ list: [Sample], start: Date?) -> (samples: [Sample], began: Date?) {
        var first = list.endIndex
        while first > 0 {
            let next = list[first - 1]
            if let start, next.at < start { break }
            if first < list.endIndex, list[first].share > next.share + noise {
                return (Array(list[first...]), list[first].at)
            }
            first -= 1
        }
        return (Array(list[first...]), nil)
    }
}
