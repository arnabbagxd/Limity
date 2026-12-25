import Foundation

struct ModelShare: Equatable, Sendable { let name: String; let share: Double }

/// Which models did the most work in the last 7 days, from the logs Claude Code and Codex keep on this Mac.
/// Counts output tokens (thinking included): the text a model wrote. Input is mostly the same context
/// read again from cache on every call, so it measures how long a chat is, not how much a model did.
actor ModelUse {
    struct Week: Equatable, Sendable {
        var models: [ModelShare]?
        /// Nil when none of the models has a known price
        var cost: Cost?
    }

    static let period: TimeInterval = 7 * 86400
    static let other = "Other models"

    private let claude: [URL], codex: [URL]
    private var files: [Service: [String: LogFile]] = [:]

    init(claude: URL = ModelUse.folder("CLAUDE_CONFIG_DIR", ".claude"), codex: URL = ModelUse.folder("CODEX_HOME", ".codex")) {
        self.claude = [claude.appending(path: "projects")]
        self.codex = [codex.appending(path: "sessions"), codex.appending(path: "archived_sessions")]
    }

    static func folder(_ variable: String, _ fallback: String,
                       _ environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
        if let path = environment[variable], !path.isEmpty {
            return URL(filePath: (path as NSString).expandingTildeInPath, directoryHint: .isDirectory)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appending(path: fallback)
    }

    /// Most used first, at most 4 models and then "Other models". Nil when there's nothing to show.
    func shares(_ service: Service, now: Date = .now) throws -> [ModelShare]? { try week(service, now: now).models }

    /// Throws only when cancelled; files already read are kept for the next call.
    func week(_ service: Service, now: Date = .now) throws -> Week {
        guard service == .claude || service == .codex else { return Week() }
        let start = now.addingTimeInterval(-Self.period)
        var known = files[service] ?? [:]
        var found: Set<String> = []
        for (path, stamp) in try Self.recent(service == .claude ? claude : codex, since: start) {
            try Task.checkCancellation()
            found.insert(path)
            var file = known[path] ?? LogFile(service)
            guard file.stamp != stamp else { continue }
            guard (try? file.read(path, stamp, since: start)) != nil else {
                try Task.checkCancellation()
                continue
            }
            known[path] = file
            files[service] = known
        }
        known = known.filter { found.contains($0.key) }
        files[service] = known
        let answers = Self.answers(Array(known.values), since: start)
        return Week(models: Self.shares(answers), cost: Self.cost(answers))
    }

    /// Each answer once
    private static func answers(_ files: [LogFile], since start: Date) -> [LogFile.Answer] {
        let covered = files.reduce(into: Set<Int>()) { $0.formUnion($1.covered) }
        var answers: [Int: LogFile.Answer] = [:]
        for answer in files.lazy.flatMap(\.answers) where answer.date >= start && !covered.contains(answer.id) {
            // Early lines of one answer can hold a smaller count than the last.
            if let old = answers[answer.id], old.tokens >= answer.tokens { continue }
            answers[answer.id] = answer
        }
        // Codex's own approval check, not a model anyone picks
        return answers.values.filter { $0.model != "codex-auto-review" }
    }

    private static func cost(_ answers: [LogFile.Answer]) -> Cost? {
        var cost = Cost(dollars: 0), priced = false
        for answer in answers {
            if let price = Price.of(answer.model) { cost.dollars += price.dollars(answer.usage); priced = true }
            else { cost.complete = false }
        }
        return priced ? cost : nil
    }

    private static func shares(_ answers: [LogFile.Answer]) -> [ModelShare]? {
        var totals: [String: Int] = [:]
        for answer in answers { totals[answer.model, default: 0] += answer.tokens }
        var named: [String: Int] = [:]
        for (model, tokens) in totals where tokens > 0 { named[name(model), default: 0] += tokens }
        let sum = Double(named.values.reduce(0, +))
        guard sum > 0 else { return nil }
        let sorted = named.sorted { ($1.value, $0.key) < ($0.value, $1.key) }
        var shares = sorted.prefix(4).map { ModelShare(name: $0.key, share: Double($0.value) / sum) }
        let rest = sorted.dropFirst(4).reduce(0) { $0 + $1.value }
        if rest > 0 { shares.append(ModelShare(name: other, share: Double(rest) / sum)) }
        return shares
    }

    private static func recent(_ folders: [URL], since start: Date) throws -> [(String, LogFile.Stamp)] {
        var result: [(String, LogFile.Stamp)] = []
        for folder in folders {
            guard let paths = FileManager.default.enumerator(atPath: folder.path) else { continue }
            while let path = paths.nextObject() as? String {
                try Task.checkCancellation()
                guard path.hasSuffix(".jsonl") else { continue }
                let full = folder.path + "/" + path
                var info = stat()
                guard stat(full, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { continue }
                let stamp = LogFile.Stamp(info)
                if stamp.date >= start.timeIntervalSince1970 { result.append((full, stamp)) }
            }
        }
        return result
    }

    // MARK: Names

    /// "claude-opus-5-6" is "Opus 5.6", "gpt-5.5-codex" is "GPT-5.5 Codex". Any other form stays as it is.
    static func name(_ id: String) -> String {
        let plain = id.replacing(/\[[^\]]*\]$/, with: "")
        if let match = plain.firstMatch(of: /(?:^|[.\/])claude-(.+)$/) { return claudeName(String(match.1)) ?? plain }
        if plain.hasPrefix("gpt-") || plain.hasPrefix("codex-") { return gptName(plain) ?? plain }
        return plain
    }

    private static func claudeName(_ rest: String) -> String? {
        let parts = rest.replacing(/(-v\d+(:\d+)?)$/, with: "").replacing(/[-@]\d{8}$/, with: "")
            .replacing(/-latest$/, with: "").split(separator: "-").map(String.init)
        guard let first = parts.firstIndex(where: isVersion) else { return nil }
        let version = parts[first...].prefix(while: isVersion)
        let words = parts[..<first] + parts[version.endIndex...]
        guard let family = words.first, words.allSatisfy({ $0.allSatisfy(\.isLetter) }) else { return nil }
        return ([family.capitalized, version.joined(separator: ".")] + words.dropFirst().map(\.capitalized)).joined(separator: " ")
    }

    private static func isVersion(_ part: String) -> Bool { part.wholeMatch(of: /\d{1,2}(\.\d{1,2})?/) != nil }

    private static func gptName(_ id: String) -> String? {
        var parts = id.replacing(/-\d{4}-\d{2}-\d{2}$/, with: "").replacing(/-latest$/, with: "")
            .split(separator: "-").map(String.init)
        guard parts.count > 1 else { return nil }
        if parts[0] == "gpt" {
            guard parts[1].first?.isNumber == true else { return nil }
            parts.replaceSubrange(0...1, with: ["GPT-" + parts[1]])
            return ([parts[0]] + parts.dropFirst().map(\.capitalized)).joined(separator: " ")
        }
        return parts.map(\.capitalized).joined(separator: " ")
    }
}

/// One log and what was found in it. Logs only grow, so the next read starts where the last one stopped.
struct LogFile: Sendable {
    struct Stamp: Equatable {
        let size: Int64, date: TimeInterval, node: UInt64
        init(_ info: stat) {
            size = info.st_size
            date = Double(info.st_mtimespec.tv_sec) + Double(info.st_mtimespec.tv_nsec) / 1e9
            node = info.st_ino
        }
    }
    struct Answer {
        let id: Int, date: Date, model: String, usage: Tokens
        var tokens: Int { usage.output }
    }

    private(set) var stamp: Stamp?
    private(set) var answers: [Answer] = []
    /// Codex token events already counted through their usage record, so a copy in another file isn't counted.
    private(set) var covered: Set<Int> = []

    private let service: Service
    private var offset: Int64 = 0
    /// The last bytes before the offset. If they changed, the file was rewritten.
    private var tail = Data()
    private var model: String?
    private var total: Usage?, record: Usage?

    init(_ service: Service) { self.service = service }

    static let piece = 256 * 1024
    /// Longer lines are skipped, to keep memory flat.
    static let longest = 16 * 1024 * 1024

    mutating func read(_ path: String, _ now: Stamp, since start: Date) throws {
        let handle = open(path, O_RDONLY | O_CLOEXEC)
        guard handle >= 0 else { throw CocoaError(.fileReadUnknown) }
        defer { close(handle) }
        if let stamp, stamp.node != now.node || now.size < offset || !sameTail(handle) { self = LogFile(service) }
        answers.removeAll { $0.date < start }

        let buffer = UnsafeMutableRawPointer.allocate(byteCount: Self.piece, alignment: 16)
        defer { buffer.deallocate() }
        var part = Data(), skipping = false, position = offset
        while true {
            try Task.checkCancellation()
            let count = pread(handle, buffer, Self.piece, position)
            guard count >= 0 else { throw CocoaError(.fileReadUnknown) }
            if count == 0 { break }
            autoreleasepool {
                var from = 0
                while from < count, let end = memchr(buffer + from, 10, count - from) {
                    let length = end - (buffer + from)
                    if skipping {
                        skipping = false
                    } else if part.isEmpty {
                        line(UnsafeRawBufferPointer(start: buffer + from, count: length), since: start)
                    } else {
                        part.append(Data(bytes: buffer + from, count: length))
                        part.withUnsafeBytes { line($0, since: start) }
                    }
                    part = Data()
                    from += length + 1
                    offset = position + Int64(from)
                }
                if !skipping { part.append(Data(bytes: buffer + from, count: count - from)) }
                if part.count > Self.longest { part = Data(); skipping = true }
            }
            position += Int64(count)
        }
        tail = Self.tail(handle, before: offset)
        stamp = now
    }

    private func sameTail(_ handle: Int32) -> Bool { Self.tail(handle, before: offset) == tail }

    private static func tail(_ handle: Int32, before offset: Int64) -> Data {
        let count = Int(min(offset, 256))
        var data = Data(count: count)
        let got = data.withUnsafeMutableBytes { pread(handle, $0.baseAddress, count, offset - Int64(count)) }
        return got == count ? data : Data()
    }

    // MARK: Lines

    private struct ClaudeLine: Decodable {
        struct Message: Decodable { let id: String?, model: String?, usage: ClaudeUsage? }
        let type: String, timestamp: String, uuid: String?, message: Message
    }
    fileprivate struct CodexLine: Decodable {
        struct Info: Decodable { let total_token_usage: Usage, last_token_usage: Usage }
        struct Payload: Decodable { let type: String?, model: String?, response_id: String?, usage: Usage?, info: Info? }
        let type: String, timestamp: String, payload: Payload
    }
    /// What Claude reads from the cache or writes to it is not part of `input_tokens`.
    private struct ClaudeUsage: Decodable {
        struct Written: Decodable { let ephemeral_1h_input_tokens: Int? }
        let input_tokens: Int?, cache_read_input_tokens: Int?, cache_creation_input_tokens: Int?, output_tokens: Int?
        let cache_creation: Written?, speed: String?

        var tokens: Tokens {
            let written = cache_creation_input_tokens ?? 0, long = min(written, cache_creation?.ephemeral_1h_input_tokens ?? 0)
            return Tokens(input: input_tokens ?? 0, cached: cache_read_input_tokens ?? 0, written: written - long, writtenLong: long,
                          output: output_tokens ?? 0, fast: speed == "fast")
        }
    }
    /// For Codex it is.
    struct Usage: Decodable, Hashable {
        let input_tokens: Int?, cached_input_tokens: Int?, output_tokens: Int?
        let cache_write_input_tokens: Int?

        var tokens: Tokens {
            let cached = cached_input_tokens ?? 0, written = cache_write_input_tokens ?? 0
            return Tokens(input: max(0, (input_tokens ?? 0) - cached - written), cached: cached, written: written, output: output_tokens ?? 0)
        }

        // Not every line about one answer has the cache writes, so they don't make it another answer.
        static func == (a: Usage, b: Usage) -> Bool {
            (a.input_tokens, a.cached_input_tokens, a.output_tokens) == (b.input_tokens, b.cached_input_tokens, b.output_tokens)
        }
        func hash(into hasher: inout Hasher) {
            hasher.combine(input_tokens); hasher.combine(cached_input_tokens); hasher.combine(output_tokens)
        }
    }

    private mutating func line(_ bytes: UnsafeRawBufferPointer, since start: Date) {
        if service == .claude { claude(bytes, start) } else { codex(bytes, start) }
    }

    private static func has(_ bytes: UnsafeRawBufferPointer, _ word: StaticString) -> Bool {
        guard let base = bytes.baseAddress else { return false }
        return memmem(base, bytes.count, word.utf8Start, word.utf8CodeUnitCount) != nil
    }

    private static func decode<T: Decodable>(_ type: T.Type, _ bytes: UnsafeRawBufferPointer) -> T? {
        guard let base = bytes.baseAddress else { return nil }
        let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: base), count: bytes.count, deallocator: .none)
        return try? JSONDecoder().decode(type, from: data)
    }

    private mutating func claude(_ bytes: UnsafeRawBufferPointer, _ start: Date) {
        guard Self.has(bytes, "\"assistant\""), Self.has(bytes, "\"output_tokens\""),
              let line = Self.decode(ClaudeLine.self, bytes), line.type == "assistant",
              let model = line.message.model, model != "<synthetic>",
              let usage = line.message.usage?.tokens, usage.output > 0,
              let id = line.message.id ?? line.uuid,
              let date = Self.date(line.timestamp), date >= start else { return }
        // One answer is written as several lines, one after another.
        if let last = answers.last, last.id == id.hashValue, last.tokens >= usage.output { return }
        answers.append(Answer(id: id.hashValue, date: date, model: model, usage: usage))
    }

    private mutating func codex(_ bytes: UnsafeRawBufferPointer, _ start: Date) {
        guard Self.has(bytes, "\"token_count\"") || Self.has(bytes, "\"token_usage_record\"") || Self.has(bytes, "\"turn_context\""),
              let line = Self.decode(CodexLine.self, bytes) else { return }
        let payload = line.payload
        if line.type == "turn_context" {
            model = payload.model ?? model
        } else if line.type == "token_usage_record", let usage = payload.usage, let id = payload.response_id {
            record = usage
            add(id.hashValue, line.timestamp, usage, start)
        } else if line.type == "event_msg", payload.type == "token_count", let info = payload.info, info.total_token_usage != total {
            total = info.total_token_usage
            let id = info.hash
            // Newer versions write a record for each answer and then this event about the same one.
            if info.last_token_usage == record { covered.insert(id) } else { add(id, line.timestamp, info.last_token_usage, start) }
            record = nil
        }
    }

    private mutating func add(_ id: Int, _ time: String, _ usage: Usage, _ start: Date) {
        guard let model, usage.tokens.output > 0, let date = Self.date(time), date >= start else { return }
        answers.append(Answer(id: id, date: date, model: model, usage: usage.tokens))
    }

    private static func date(_ text: String) -> Date? {
        (try? Date(text, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: true))) ?? (try? Date(text, strategy: .iso8601))
    }
}

private extension LogFile.CodexLine.Info {
    var hash: Int {
        var hasher = Hasher()
        hasher.combine(total_token_usage)
        hasher.combine(last_token_usage)
        return hasher.finalize()
    }
}
