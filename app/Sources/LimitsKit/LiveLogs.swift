import Foundation

/// Notices new answers in the logs Codex and Claude Code keep on this Mac, without asking any server.
///
/// macOS reports a change to a file only once the file is closed, and a session can keep its log open for hours.
/// So the sizes are compared instead: often for logs in use, and now and then for all of them.
actor LiveLogs {
    struct News: Equatable, Sendable {
        /// Claude Code got a new answer. Its log doesn't say what is left.
        var claude = false
        /// The newest limits Codex wrote down
        var codex: Codex.Live?
    }

    private struct File { var offset: Int64, changed: Double }

    /// More than this at once is only read from the end, where the newest entries are.
    static let most: Int64 = 1024 * 1024
    private static let recent: Double = 3 * 3600

    private let folders: [Service: [URL]]
    private var files: [Service: [String: File]] = [:]

    init(claude: URL = ModelUse.folder("CLAUDE_CONFIG_DIR", ".claude"), codex: URL = ModelUse.folder("CODEX_HOME", ".codex")) {
        folders = [.claude: [claude.appending(path: "projects")], .codex: [codex.appending(path: "sessions")]]
    }

    /// The first look at a tool only remembers where its logs end, so old entries are never news.
    func look(_ services: Set<Service>, all: Bool, now: Date = .now) -> News {
        var news = News()
        files = files.filter { services.contains($0.key) }
        for service in services {
            guard let folders = folders[service] else { continue }
            let first = files[service] == nil
            var known = files[service] ?? [:]
            var paths: [String]
            if first || all {
                paths = folders.flatMap(Self.logs)
                let found = Set(paths)
                known = known.filter { found.contains($0.key) }
            } else {
                paths = known.filter { $0.value.changed >= now.timeIntervalSince1970 - Self.recent }.map(\.key)
                if service == .codex { paths += folders.flatMap { Self.today($0, now) }.filter { known[$0] == nil } }
            }
            for path in paths {
                var info = stat()
                guard stat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { known[path] = nil; continue }
                var file = known[path] ?? File(offset: first ? info.st_size : 0, changed: 0)
                file.changed = Double(info.st_mtimespec.tv_sec)
                if info.st_size < file.offset { file.offset = 0 }
                if info.st_size > file.offset {
                    for line in Self.added(path, &file.offset, size: info.st_size) { Self.read(line, service, &news) }
                }
                known[path] = file
            }
            files[service] = known
        }
        return news
    }

    private static func read(_ line: Data, _ service: Service, _ news: inout News) {
        if service == .codex {
            if let live = Codex.Live(line), live.date > news.codex?.date ?? .distantPast { news.codex = live }
        } else if !news.claude {
            // Checking the limits adds no answer to a log, so a check can never set off the next one.
            func has(_ text: String) -> Bool { line.range(of: Data(text.utf8)) != nil }
            news.claude = has("\"type\":\"assistant\"") && has("\"output_tokens\"") && !has("\"<synthetic>\"")
        }
    }

    private static func logs(_ folder: URL) -> [String] {
        guard let paths = FileManager.default.enumerator(atPath: folder.path) else { return [] }
        return paths.compactMap { ($0 as? String).flatMap { $0.hasSuffix(".jsonl") ? folder.path + "/" + $0 : nil } }
    }

    /// Codex puts a new session in a folder for the day, so new ones are found without looking everywhere.
    private static func today(_ folder: URL, _ now: Date) -> [String] {
        let day = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: now)
        let path = folder.path + String(format: "/%04d/%02d/%02d", day.year!, day.month!, day.day!)
        return (try? FileManager.default.contentsOfDirectory(atPath: path))?.filter { $0.hasSuffix(".jsonl") }.map { path + "/" + $0 } ?? []
    }

    /// The complete lines after the offset. A line still being written waits for the next look.
    private static func added(_ path: String, _ offset: inout Int64, size: Int64) -> [Data] {
        guard let handle = FileHandle(forReadingAtPath: path) else { return [] }
        defer { try? handle.close() }
        let start = max(offset, size - most)
        guard (try? handle.seek(toOffset: UInt64(start))) != nil,
              let data = try? handle.read(upToCount: Int(size - start)), !data.isEmpty else { return [] }
        guard let end = data.lastIndex(of: 10) else {
            if start > offset { offset = start }
            return []
        }
        offset = start + Int64(end - data.startIndex) + 1
        return data[..<end].split(separator: 10).map { Data($0) }
    }
}

extension Codex {
    /// The limits Codex writes in its log after each answer
    struct Live: Equatable, Sendable {
        struct Limit: Equatable, Sendable { let name: String, used: Double, reset: Date }
        let date: Date
        let limits: [Limit]

        private struct Line: Decodable {
            struct Payload: Decodable { let type: String, rate_limits: Limits? }
            struct Limits: Decodable { let limit_id: String?, primary, secondary: Period? }
            struct Period: Decodable { let used_percent: Double, window_minutes: Int, resets_at: Double? }
            let timestamp: String, payload: Payload
        }

        init(date: Date, limits: [Limit]) { self.date = date; self.limits = limits }

        init?(_ line: Data) {
            guard line.range(of: Data("\"rate_limits\"".utf8)) != nil,
                  let entry = try? JSONDecoder().decode(Line.self, from: line), entry.payload.type == "token_count",
                  // Codex also writes other limits here, such as one for a single model.
                  let limits = entry.payload.rate_limits, limits.limit_id == "codex",
                  let date = try? Date(entry.timestamp, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true)) else { return nil }
            let periods = [limits.primary, limits.secondary].compactMap(\.self)
            let known = periods.compactMap { period -> Limit? in
                guard let reset = period.resets_at, period.used_percent.isFinite, period.used_percent >= 0,
                      let name = try? Codex.name(minutes: period.window_minutes) else { return nil }
                return Limit(name: name, used: period.used_percent, reset: Date(timeIntervalSince1970: reset))
            }
            guard !known.isEmpty, known.count == periods.count else { return nil }
            self.init(date: date, limits: known)
        }

        enum Fit { case use(Reading, changed: Bool), old, ask }

        /// A log can be from another account or an old chat. It only counts when it goes on from the last reading:
        /// the same limits with the same resets, and no less used. Anything else needs a real check.
        func fit(_ last: Reading, now: Date) -> Fit {
            guard date > last.observedAt, date <= now + 60, date > now - 600 else { return .old }
            guard limits.count == last.windows.count else { return .ask }
            var windows: [Window] = [], changed = false
            for old in last.windows {
                guard let limit = limits.first(where: { $0.name == old.name }), let reset = old.resetsAt, reset > now,
                      abs(limit.reset.timeIntervalSince(reset)) <= 120,
                      let left = try? Remaining.usedPercent(limit.used) else { return .ask }
                // Two chats at once can write in the wrong order.
                if left.share > old.remaining.share + 1e-9 { return .old }
                if left.share < old.remaining.share - 1e-9 { changed = true }
                guard let window = try? Window(old.name, left, reset) else { return .ask }
                windows.append(window)
            }
            guard let reading = try? Reading(windows, at: min(date, now), extras: last.extras) else { return .ask }
            return .use(reading, changed: changed)
        }
    }

    static func name(minutes: Int) throws -> String {
        guard (1...525600).contains(minutes) else { throw Failure.invalid }
        return minutes == 10080 ? "Weekly" : minutes % 60 == 0 ? "\(minutes / 60) hours" : "\(minutes) min"
    }
}
