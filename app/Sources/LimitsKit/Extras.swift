import Foundation

enum Credits: Codable, Equatable {
    case unlimited, balance(Decimal)

    func label(locale: Locale = .autoupdatingCurrent) -> String {
        switch self {
        case .unlimited: return "Unlimited credits"
        case .balance(let value):
            return value.formatted(.number.locale(locale).precision(.fractionLength(0))) + " credits left"
        }
    }
}

struct Grant: Codable {
    let count: Int
    var start: Date?
    var end: Date?
    var title: String?
}

struct Bank {
    let label: String
    let expiry: Date?
    let urgent: Bool

    init?(_ grants: [Grant], now: Date) {
        let active = grants.filter { ($0.start ?? .distantPast) <= now && now < ($0.end ?? .distantFuture) }
        var count = 0
        for grant in active {
            guard grant.count > 0, grant.count <= Int.max - count else { return nil }
            count += grant.count
        }
        guard count > 0 else { return nil }
        label = count == 1 ? "1 banked reset" + (active.first?.title.map { " · " + $0 } ?? "")
                           : "\(count) banked resets"
        expiry = active.compactMap(\.end).min()
        urgent = expiry.map { $0.timeIntervalSince(now) <= 3 * 86400 } ?? false
    }
}

enum Extras: Codable {
    case duet(end: Date?, grants: [Grant])
    case codex(credits: Credits?, grants: [Grant])

    func bank(at now: Date) -> Bank? {
        switch self {
        case .duet(_, let grants), .codex(_, let grants): Bank(grants, now: now)
        }
    }
}

// Skip individual malformed entries without decoding unrelated fields.
struct Entry<Value: Decodable>: Decodable {
    let value: Value?
    init(from decoder: Decoder) throws { value = try? Value(from: decoder) }
}

struct Timestamp: Decodable {
    let date: Date
    init(from decoder: Decoder) throws {
        let field = try decoder.singleValueContainer()
        let raw: Any
        if let iso = try? field.decode(String.self) { raw = iso }
        else { raw = try field.decode(Double.self) }
        guard let date = try JSON(raw: raw).date() else { throw Failure.invalid }
        self.date = date
    }
}
