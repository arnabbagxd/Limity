import Foundation

/// The tool to use while another one is low
struct Suggestion {
    let row: ToolRow
    let percent: String
    /// There was only one tool to choose from.
    let only: Bool

    /// Only a tool with a fresh number that isn't low and shouldn't run out itself. Nil when there is no good one.
    static func best(_ rows: [ToolRow], besides id: String? = nil, now: Date) -> Suggestion? {
        let good = rows.filter { row in
            guard row.id != id, row.state == .ok, let limit = row.tightest(now), !limit.low else { return false }
            return !row.outlook.warns && !row.outlook(.hourly, now).warns
        }
        guard let first = good.min(by: { ($1.left(now)!, $0.name) < ($0.left(now)!, $1.name) }), let limit = first.tightest(now) else { return nil }
        return Suggestion(row: first, percent: limit.percent, only: good.count == 1)
    }

    /// "Muse has the most left, 88%"
    var text: String { only ? "\(row.name) has \(percent) left" : "\(row.name) has the most left, \(percent)" }
}

extension Dashboard {
    /// The line above the list, only while a tool is low or used up
    var suggestion: Suggestion? {
        let tools = tools
        guard tools.contains(where: { $0.state == .ok && $0.tightest(now)?.low == true }) else { return nil }
        return Suggestion.best(tools, now: now)
    }
}
