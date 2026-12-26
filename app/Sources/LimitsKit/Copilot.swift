import Foundation

/// GitHub Copilot, read through GitHub's own command, so Limity never sees the person's GitHub token.
/// GitHub doesn't document this address, so it can change.
enum Copilot {
    static let arguments = ["api", "/copilot_internal/user", "--hostname", "github.com"]

    /// What a failed `gh` says. Nil when it's another problem.
    static func problem(_ text: String) -> Failure? {
        if text.contains("gh auth login") || text.contains("Bad credentials") || text.contains("HTTP 401") { return .login }
        return text.contains("HTTP 404") ? .unavailable : nil
    }

    static func parse(_ text: String, now: Date = .now) throws -> Reading {
        let data = try JSON(text), quotas = data["quota_snapshots"]
        let reset = try reset(data)
        // Paid plans count premium requests. The free plan counts chats and completions.
        let kinds = [("premium_interactions", "Monthly"), ("chat", "Chat monthly"), ("completions", "Completions monthly")]
        let windows = try kinds.compactMap { key, name -> Window? in
            let quota = quotas[key]
            // Something unlimited can't run out, and 0 allowed means it isn't in the plan.
            guard !quota.absent, !quota.null, quota["unlimited"].bool != true, try quota["entitlement"].number > 0 else { return nil }
            // Extra paid requests can take the share below zero.
            let over = try quota["overage_count"].absent ? 0 : quota["overage_count"].number
            let left = over > 0 ? 0 : try quota["percent_remaining"].number
            return try Window(name, .fraction(min(100, left) / 100), reset)
        }
        guard !windows.isEmpty else { throw Failure.unavailable }
        // The first one becomes the tool's main number, so it has to be the one closest to running out.
        let order = windows.enumerated().sorted { ($0.element.remaining.share, $0.offset) < ($1.element.remaining.share, $1.offset) }
        return try Reading(order.map(\.element), at: now)
    }

    private static func reset(_ data: JSON) throws -> Date? {
        if let date = try data["quota_reset_date_utc"].date() { return date }
        guard let day = data["quota_reset_date"].string else { return nil }
        return try JSON(raw: day.contains("T") ? day : day + "T00:00:00Z").date()
    }
}
