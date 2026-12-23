import Foundation

/// One entry of a saved list, or nil when it is damaged, so the rest can still be read.
struct Saved<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: Decoder) { value = try? Value(from: decoder) }
}

extension URL {
    /// Keeps a copy of a file that couldn't be read in full, because the next save replaces it.
    func setAsideDamaged() {
        let copy = deletingPathExtension().appendingPathExtension("damaged." + pathExtension)
        try? FileManager.default.removeItem(at: copy)
        try? FileManager.default.copyItem(at: self, to: copy)
    }
}

enum Service: String, Codable, CaseIterable {
    case claude = "Claude", duet = "Claude Duet", codex = "ChatGPT (Codex limits)"
    case antigravity = "Antigravity", gemini = "Gemini", muse = "Muse", grok = "Grok Bot"

    /// Shorter than the stored name, which is the key in status.json.
    var short: String { self == .codex ? "ChatGPT" : rawValue }

    var loginMessage: String? {
        switch self {
        case .claude: "Sign in to Claude Code in Terminal."
        case .codex: "Sign in to the ChatGPT app."
        case .antigravity: "Sign in to Antigravity."
        case .duet: "Sign in to see Duet credit and banked resets."
        default: nil
        }
    }
}

enum Failure: String, Error, Codable {
    case invalid, timeout, command, web, challenge, missing, login, unavailable, browser
    var message: String {
        switch self {
        case .timeout: "The check took too long."
        case .invalid: "We couldn’t read the usage details."
        case .command: "The command couldn’t check usage."
        case .challenge: "The site needs browser verification."
        case .web: "We couldn’t reach the service."
        case .missing: "The command isn’t installed."
        case .login: "Sign in to check usage."
        case .unavailable: "Usage isn’t available on this account."
        case .browser: "Open your browser to check usage."
        }
    }
    func text(for service: Service) -> String { self == .login ? service.loginMessage ?? message : message }
}

enum Remaining: Codable {
    case fraction(Double), dollars(left: Double, limit: Double)
    var share: Double {
        switch self {
        case .fraction(let value): value
        case .dollars(let left, let limit): left / limit
        }
    }
    static func usedPercent(_ used: Double) throws -> Self {
        guard used.isFinite, used >= 0 else { throw Failure.invalid }
        return .fraction(max(0, 100 - used) / 100)
    }
    var valid: Bool {
        if case .dollars(_, let limit) = self, !limit.isFinite || limit <= 0 { return false }
        return (0...1).contains(share)
    }
}

struct Window: Codable {
    let name: String
    let remaining: Remaining
    let resetsAt: Date?

    init(_ name: String, _ remaining: Remaining, _ reset: Date?) throws {
        guard !name.isEmpty, remaining.valid, reset.map(Self.sensible) ?? true else { throw Failure.invalid }
        self.name = name
        self.remaining = remaining
        resetsAt = reset
    }

    static func sensible(_ date: Date) -> Bool {
        (946684800..<4102444800).contains(date.timeIntervalSince1970)
    }

    static let daily = "Daily"

    /// True for limits of a day or less, which say nothing about the longer allowance.
    var short: Bool { name == Self.daily || name.hasSuffix("hours") || name.hasSuffix("min") }

    func expired(_ now: Date) -> Bool { resetsAt.map { $0 <= now } ?? false }
}

struct Reading: Codable {
    let observedAt: Date
    let windows: [Window]
    let extras: Extras?
    init(_ windows: [Window], at date: Date = .now, extras: Extras? = nil) throws {
        self.extras = extras
        guard !windows.isEmpty || extras != nil, Window.sensible(date) else { throw Failure.invalid }
        self.windows = windows
        observedAt = date
    }

    enum CodingKeys: CodingKey { case observedAt, windows, extras }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let rows = try c.decode([Window].self, forKey: .windows)
        try self.init(rows.map { try Window($0.name, $0.remaining, $0.resetsAt) },
                      at: c.decode(Date.self, forKey: .observedAt), extras: c.decodeIfPresent(Extras.self, forKey: .extras))
    }
}

enum ServiceState: Codable {
    case loading, ready(Reading, failure: Failure?), needsSignIn(last: Reading?)
    case toolNotInstalled, notAvailable(String), failed(Failure)

    var reading: Reading? {
        switch self {
        case .ready(let r, _): r
        case .needsSignIn(let r): r
        default: nil
        }
    }

    var dormant: Bool {
        switch self {
        case .needsSignIn, .toolNotInstalled, .ready(_, .missing): true
        default: false
        }
    }

    func after(_ result: Result<Reading, Failure>) -> Self {
        switch result {
        case .success(let r): return .ready(r, failure: nil)
        case .failure(.login): return .needsSignIn(last: reading)
        case .failure(.unavailable):
            return .notAvailable("Not in your plan")
        case .failure(let issue):
            if case .needsSignIn = self { return self }
            if let reading { return .ready(reading, failure: issue) }
            return issue == .missing ? .toolNotInstalled : .failed(issue)
        }
    }
}

struct JSON {
    private let raw: Any?
    init(_ text: String) throws {
        guard let value = try? JSONSerialization.jsonObject(with: Data(text.utf8)) else { throw Failure.invalid }
        raw = value
    }
    init(raw: Any?) { self.raw = raw }
    subscript(_ key: String) -> JSON { JSON(raw: (raw as? [String: Any])?[key]) }
    var array: [JSON] { (raw as? [Any] ?? []).map(JSON.init(raw:)) }
    var isArray: Bool { raw is [Any] }
    var string: String? { raw as? String }
    var absent: Bool { raw == nil }
    var null: Bool { raw is NSNull }
    var bool: Bool? {
        guard let n = raw as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
        return n.boolValue
    }
    var number: Double {
        get throws {
            guard bool == nil, let n = (raw as? NSNumber)?.doubleValue, n.isFinite, n >= 0 else {
                throw Failure.invalid
            }
            return n
        }
    }
    var left: Remaining {
        get throws { try .usedPercent(number) }
    }
    func date(milliseconds: Bool = false) throws -> Date? {
        if absent || null { return nil }
        if let s = string, s.contains("T") {
            // Foundation normalizes impossible days and accepts trailing garbage.
            let format = /([0-9]{4})-([0-9]{2})-([0-9]{2})T(?:[01][0-9]|2[0-3]):[0-5][0-9]:[0-5][0-9](?:\.[0-9]+)?(?:Z|[+-](?:0[0-9]|1[0-4]):?[0-5][0-9])/
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .gmt
            guard let m = s.wholeMatch(of: format),
                  DateComponents(year: Int(m.1), month: Int(m.2), day: Int(m.3))
                    .isValidDate(in: calendar),
                  let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: s.contains(".")).parse(s),
                  Window.sensible(date) else { throw Failure.invalid }
            return date
        }
        let seconds: Double
        if milliseconds, let s = string, let n = Double(s) { seconds = n / 1000 }
        else { seconds = try number / (milliseconds ? 1000 : 1) }
        let d = Date(timeIntervalSince1970: seconds)
        guard Window.sensible(d) else { throw Failure.invalid }
        return d
    }
}
