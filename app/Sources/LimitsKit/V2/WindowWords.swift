import Foundation

/// Words used only in the main window. Everything shared is in `Words` and `WallClock`.
enum WindowWords {
    /// "Fri"
    static func weekday(_ date: Date) -> String { WallClock().day(date, now: date + 86400) }

    /// "Fri 25 Dec", always with the date
    static func day(_ date: Date) -> String { WallClock().day(date, now: date - 30 * 86400) }

    static func percent(_ share: Double) -> String { "\(Int((share * 100).rounded()))%" }

    /// "Weekly limit", "5-hour limit"
    static func limit(_ window: Window) -> String { window.name.replacing(" hours", with: "-hour") + " limit" }

    /// Failure messages end in a full stop, short strings here don't.
    static func short(_ issue: Failure) -> String { issue.message.hasSuffix(".") ? String(issue.message.dropLast()) : issue.message }

    /// What went wrong with a check, naming the tool where that says more
    static func problem(_ issue: Failure, _ name: String) -> String { issue == .web ? "Couldn’t reach " + name : short(issue) }

    /// The same for a one-line row, beside a button
    static func brief(_ issue: Failure) -> String {
        switch issue {
        case .web: "Couldn’t connect"
        case .timeout: "Took too long"
        case .invalid: "Couldn’t read it"
        case .command: "Couldn’t check"
        case .challenge: "Needs verification"
        case .missing: "Not installed"
        case .login: "Not signed in"
        case .unavailable: "Not in your plan"
        case .browser: "Open your browser"
        }
    }

    /// "4 tools not up to date", nil when all are
    static func outdated(_ count: Int) -> String? {
        count == 0 ? nil : count == 1 ? "1 tool not up to date" : "\(count) tools not up to date"
    }

    static func sorted(_ order: SortOrder) -> String {
        switch order {
        case .least: "Sorted by least left"
        case .soonest: "Sorted by what runs out first"
        case .reset: "Sorted by what resets first"
        case .name: "Sorted by name"
        case .mine: "Sorted in your own order"
        }
    }

    /// `others` when these are all the tools that aren't in the list
    static func missing(_ filter: LimitFilter, _ names: [String], others: Bool = false) -> String {
        if names.count > 3 { return "\(others ? "The other " : "")\(names.count) tools have no \(filter.rawValue.lowercased()) limit" }
        return "\(Words.list(names)) \(names.count == 1 ? "has" : "have") no \(filter.rawValue.lowercased()) limit"
    }

    static func updated(_ date: Date, now: Date) -> String {
        guard now.timeIntervalSince(date) >= 60 else { return "Updated just now" }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "en_US")
        formatter.dateTimeStyle = .numeric
        return "Updated " + formatter.localizedString(for: date, relativeTo: now)
    }
}

extension ToolRow {
    /// The limit the forecast is about
    var forecasted: Window? { long ?? short }

    /// Claude's per-model limits are weekly but only named after the model.
    func label(other window: Window) -> String {
        service == .claude && Window.period(window.name) == nil ? window.name + " weekly" : window.name
    }
}
