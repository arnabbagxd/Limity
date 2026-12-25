import Foundation

/// What is likely to happen before the longer limit resets.
enum Outlook: Equatable {
    /// Not enough measured use, no reset time, or a stale reading. The text says which.
    case unknown(String)
    case lasts(spare: Double)
    case runsOut(ClosedRange<Date>, reset: Date)
    case usedUp(until: Date?)

    var warns: Bool { switch self { case .runsOut, .usedUp: true; default: false } }
}

enum RowState: Equatable {
    case ok, checking, offline
    /// Showing an older reading because the last check failed
    case stale(Failure, since: Date)
    case needsSignIn, notInstalled, unavailable(String), failed(Failure)
}

/// One tool in the list. Antigravity gives one row per pool.
struct ToolRow: Identifiable {
    let id: String
    let service: Service
    let name: String
    var note: String?
    /// A limit of a day or less, such as "5 hours" or "Daily"
    var short: Window?
    /// The longest limit
    var long: Window?
    /// Everything else, such as a per-model weekly limit. Never decides the main number.
    var others: [Window] = []
    var outlook: Outlook = .unknown("")
    var state: RowState = .ok
    var bank: Bank?
    /// Which of the tool's accounts this is, from 1
    var number = 1
    /// When the numbers were read
    var readAt: Date?
    /// Measured share left over time for the long limit, oldest first
    var samples: [Sample] = []

    /// Limits that can stop you working, ignoring any that have already reset.
    func active(_ now: Date) -> [Window] { [short, long].compactMap { $0 }.filter { !$0.expired(now) } }
    /// The tightest limit decides the tool's status.
    func tightest(_ now: Date) -> Window? { active(now).min { $0.remaining.share < $1.remaining.share } }
    func left(_ now: Date) -> Double? { tightest(now)?.remaining.share }

    /// Limits for a single model. The tool still works when one is used up.
    var models: [Window] { service == .claude ? others.filter { Window.period($0.name) == nil } : [] }

    var account: Account { Account(service, number) }
    /// The name without a pool
    var title: String { service == .antigravity ? service.short : name }

    // MARK: One kind of limit

    /// A reading good enough to add up: fresh, or a little old because the last check failed
    var counts: Bool {
        switch state { case .ok, .stale: true; default: false }
    }
    /// Has no limits of its own to wait for, such as Duet when it shares Claude's
    var silent: Bool {
        switch state {
        case .ok: short == nil && long == nil
        case .notInstalled, .unavailable: true
        default: false
        }
    }

    func matches(_ filter: LimitFilter) -> Bool {
        switch filter {
        case .all: true
        case .hourly: short?.hourly == true
        case .daily: short?.daily == true
        case .weekly: long != nil
        }
    }
    /// The limit a filter is about, unless it has already reset
    func window(_ filter: LimitFilter, _ now: Date) -> Window? {
        switch filter {
        case .all: tightest(now)
        case .weekly: long.flatMap { $0.expired(now) ? nil : $0 }
        case .hourly, .daily: short.flatMap { $0.expired(now) ? nil : $0 }
        }
    }
    /// Limits at 0 that stop you using what the filter shows. An empty week blocks the 5 hours too.
    func empty(_ filter: LimitFilter, _ now: Date) -> [Window] {
        active(now).filter { $0.remaining.share <= 0 && (filter != .weekly || $0.name == long?.name) }
    }
    /// When the tool can be used again. Nil if any empty limit has no reset time.
    func back(_ filter: LimitFilter, _ now: Date) -> Date? {
        let dates = empty(filter, now).map(\.resetsAt)
        return dates.contains(nil) ? nil : dates.compactMap { $0 }.max()
    }
    func outlook(_ filter: LimitFilter, _ now: Date) -> Outlook {
        guard filter == .hourly || filter == .daily, long != nil else { return outlook }
        return Forecast.outlook(short, samples: [], state: state, now: now)
    }
}

struct Sample: Codable, Equatable { let at: Date; let share: Double }

extension Window {
    /// How long a limit lasts, read from its name. Nil for names such as "Credit" or "Included".
    static func period(_ name: String) -> TimeInterval? {
        if name.lowercased().hasSuffix("weekly") { return 168 * 3600 }
        if name.lowercased().hasSuffix("monthly") { return 30 * 86400 }
        if name == daily { return 86400 }
        guard let match = name.firstMatch(of: /(?:^| )([0-9]+) (hours?|min)$/), let number = Double(match.1), number > 0 else { return nil }
        return number * (match.2 == "min" ? 60 : 3600)
    }
    /// A day or less. ChatGPT can report a month as "720 hours", which isn't short.
    static func brief(_ name: String) -> Bool { name == daily || period(name).map { $0 <= 86400 } == true }

    var brief: Bool { Self.brief(name) }
    var daily: Bool { Self.period(name) == 86400 }
    var hourly: Bool { brief && !daily }
}
