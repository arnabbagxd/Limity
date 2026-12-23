import Foundation

enum Codex {
    static let input = """
    {"id":1,"method":"initialize","params":{"clientInfo":{"name":"limits","version":"1"}}}
    {"method":"initialized"}
    {"id":2,"method":"account/rateLimits/read"}

    """

    private struct Header: Decodable { let id: Int }
    private struct Reply: Decodable {
        struct Problem: Decodable { let message: String }
        struct Result: Decodable {
            let rateLimits: Limits
            let rateLimitResetCredits: Entry<Resets>?
        }
        let result: Result?
        let error: Problem?
    }
    private struct Limits: Decodable {
        let primary, secondary: Period?
        let credits: Entry<Balance>?
    }
    private struct Period: Decodable {
        let windowDurationMins: Int
        let usedPercent: Double
        let resetsAt: Timestamp?
    }
    private struct Balance: Decodable {
        let hasCredits, unlimited: Bool?
        let balance: String?

        var credits: Credits? {
            if unlimited == true { return .unlimited }
            guard hasCredits == true, let balance, balance.wholeMatch(of: /[0-9]+(?:\.[0-9]+)?/) != nil,
                  let value = Decimal(string: balance, locale: Locale(identifier: "en_US_POSIX")),
                  value.isFinite else { return nil }
            return .balance(value)
        }
    }
    private struct Resets: Decodable {
        struct Detail: Decodable {
            let status: String
            let title: String?
            let expiresAt: Timestamp?
        }
        let availableCount: Int
        let credits: [Entry<Detail>]?

        func grants(at now: Date) -> [Grant] {
            guard availableCount > 0 else { return [] }
            var grants = (credits ?? []).compactMap { entry -> Grant? in
                guard let detail = entry.value, detail.status == "available",
                      (detail.expiresAt?.date ?? .distantFuture) > now else { return nil }
                let title = detail.title?.trimmingCharacters(in: .whitespacesAndNewlines)
                return Grant(count: 1, end: detail.expiresAt?.date, title: title == "" ? nil : title)
            }
            // The server can omit details. Keep the undisclosed balance undated.
            if grants.count > availableCount { return [Grant(count: availableCount)] }
            if grants.count < availableCount { grants.append(Grant(count: availableCount - grants.count)) }
            return grants
        }
    }

    static func reply(_ line: String) -> Bool {
        (try? JSONDecoder().decode(Header.self, from: Data(line.utf8)).id) == 2
    }

    static func parse(_ text: String, now: Date = .now) throws -> Reading {
        guard let line = text.split(separator: "\n").first(where: { reply(String($0)) }),
              let data = try? JSONDecoder().decode(Reply.self, from: Data(line.utf8)) else { throw Failure.invalid }
        if let error = data.error?.message {
            throw error.range(of: "sign in|log.?in|authentica", options: [.regularExpression, .caseInsensitive]) == nil
                ? Failure.command : Failure.login
        }
        guard let result = data.result else { throw Failure.invalid }
        let limits = result.rateLimits
        let credits = limits.credits?.value?.credits
        let grants = result.rateLimitResetCredits?.value?.grants(at: now) ?? []
        let rows = try [limits.primary, limits.secondary].compactMap { item -> Window? in
            guard let item else { return nil }
            let minutes = item.windowDurationMins
            guard (1...525600).contains(minutes) else { throw Failure.invalid }
            let name = minutes == 10080 ? "Weekly" : minutes % 60 == 0 ? "\(minutes / 60) hours" : "\(minutes) min"
            return try Window(name, .usedPercent(item.usedPercent), item.resetsAt?.date)
        }
        let extras: Extras? = credits == nil && grants.isEmpty ? nil : .codex(credits: credits, grants: grants)
        return try Reading(rows, at: now, extras: extras)
    }
}
