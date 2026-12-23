import Foundation

/// The words of one popover row.
@MainActor struct PopoverText {
    let row: ToolRow
    let now: Date
    var filter = LimitFilter.all

    /// The limits whose figures are shown.
    var windows: [Window?] {
        switch filter {
        case .all: [row.short, row.long]
        case .hourly, .daily: [row.short]
        case .weekly: [row.long]
        }
    }

    /// The most useful fact, and whether it is a warning.
    var line: (text: String, warns: Bool) {
        switch row.state {
        case .checking: return ("Checking", false)
        case .offline: return ("Offline", false)
        case .stale(let issue, let since):
            return ((issue == .web ? "Offline, last read " : "Last read ") + Self.time(since, now: now), false)
        case .needsSignIn: return (hasReading ? "Sign-in expired" : "Not signed in", false)
        case .notInstalled: return ("Not installed", false)
        case .unavailable(let why): return (why, false)
        case .failed(let issue): return (Self.short(issue), false)
        case .ok: break
        }
        guard hasReading else { return (row.note ?? "No limits to show", false) }
        guard let window = row.window(filter, now) else { return ("Has reset since last read", false) }
        // An empty week blocks the shorter limits too.
        if !row.empty(filter, now).isEmpty {
            return (row.back(filter, now).map { "Back " + WallClock().moment($0, now: now) } ?? "Used up", true)
        }
        let outlook = row.outlook(filter, now)
        return outlook.warns ? (Words.outlook(outlook, now: now).0, true) : (reset(window), false)
    }

    /// A full limit with no reset time begins with the first use. A credit has no period to begin.
    private func reset(_ window: Window) -> String {
        window.resetsAt == nil && window.remaining.share >= 1 && Window.period(window.name) != nil
            ? "Starts when you use it" : Words.reset(window, now: now)
    }

    /// Per-model limits and a banked reset that is about to expire.
    var extras: [String] {
        var parts = row.others.filter { !$0.expired(now) }.map { "\($0.name) \($0.figure)" }
        if let bank = row.bank, bank.urgent {
            parts.append(bank.label + (bank.expiry.map { ", use by " + Times.reset($0) } ?? ""))
        }
        return parts
    }

    var help: String {
        ([[row.name, row.note].compactMap { $0 }.joined(separator: ", ")] + extras).joined(separator: "\n")
    }

    var spoken: String {
        let limits = action == nil ? windows.compactMap { $0 }.filter { !$0.expired(now) }.map { "\($0.name) \($0.figure)" } : []
        return ([row.name, line.text] + limits + extras).joined(separator: ", ")
    }

    enum Action { case signIn, retry }

    /// What replaces the figures when nothing can be shown until the person acts.
    var action: Action? {
        switch row.state {
        case .needsSignIn, .failed(.login): .signIn
        // Only a web page can ask for browser verification.
        case .failed(.challenge) where row.service.page != nil: .signIn
        case .failed: .retry
        default: nil
        }
    }

    var dimmed: Bool { if case .stale = row.state { true } else { false } }

    /// Counted in the footer. A tool that was never connected isn't out of date.
    var outdated: Bool {
        switch row.state {
        case .stale, .failed, .offline: true
        case .needsSignIn: hasReading
        default: false
        }
    }

    private var hasReading: Bool { row.short != nil || row.long != nil }

    /// "9:10 AM" today, otherwise the day, which is all that fits
    static func time(_ date: Date, now: Date) -> String {
        let clock = WallClock()
        return clock.distance(date, from: now) == 0 ? clock.time(date) : clock.day(date, now: now)
    }

    private static func short(_ issue: Failure) -> String {
        switch issue {
        case .timeout: "Check took too long"
        case .invalid: "Couldn’t read usage"
        case .command: "Couldn’t check usage"
        case .challenge: "Site needs verification"
        case .web: "Couldn’t connect"
        case .missing: "Not installed"
        case .login: "Not signed in"
        case .unavailable: "Not in your plan"
        case .browser: "Open your browser to update"
        }
    }
}
