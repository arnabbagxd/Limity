import Foundation

enum Times {
    static func reset(_ date: Date, zone: TimeZone = .autoupdatingCurrent) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = zone
        formatter.dateFormat = "EEE d MMM"
        return formatter.string(from: date) + ", " + WallClock(zone: zone).time(date)
    }
}

extension Window {
    var figure: String {
        switch remaining {
        case .fraction: return percent + " left"
        case .dollars(let left, let limit):
            let style = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2))
            return "$\(left.formatted(style)) of $\(limit.formatted(style)) " + (name == Self.daily ? "today" : "left")
        }
    }

    var percent: String { "\(Int((remaining.share * 100).rounded()))%" }
}

enum Allowance {
    case shared, exhausted(Date?), available(Window, Date?)

    init(_ reading: Reading, now: Date) {
        guard case .duet(let end, _) = reading.extras, (end ?? .distantFuture) > now,
              let window = reading.windows.first else { self = .shared; return }
        if window.remaining.share == 0 && !window.expired(now) {
            self = .exhausted(window.resetsAt)
        } else { self = .available(window, end) }
    }
}

extension Store {
    func menuState(_ account: Account) -> ServiceState {
        let current = state(account)
        if account.service == .duet, case .needsSignIn = current { return .needsSignIn(last: nil) }
        guard account.service == .duet, case .ready(let reading, _) = current,
              case .shared = Allowance(reading, now: now) else { return current }
        return .ready(reading, failure: nil)
    }

    func bank(for service: Service) -> Bank? {
        guard service == .claude || service == .codex else { return nil }
        let owner = service == .claude ? Account.duet : .codex
        // What was read before it was disconnected may have been used since.
        guard included(owner) else { return nil }
        let source = state(owner)
        guard case .ready(let reading, _) = source else { return nil }
        return reading.extras?.bank(at: now)
    }
}
