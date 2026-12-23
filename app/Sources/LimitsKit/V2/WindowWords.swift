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

    static func missing(_ filter: LimitFilter, _ names: [String]) -> String {
        "\(Words.list(names)) \(names.count == 1 ? "has" : "have") no \(filter.rawValue.lowercased()) limit"
    }

    static func updated(_ date: Date, now: Date) -> String {
        guard now.timeIntervalSince(date) >= 60 else { return "Updated just now" }
        let formatter = RelativeDateTimeFormatter()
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
