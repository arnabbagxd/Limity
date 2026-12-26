import Foundation

/// How long to wait between two automatic checks of a tool.
enum Pace {
    static let usual: TimeInterval = 600, busy: TimeInterval = 180
    /// These load a whole web page each time.
    static let busyPage: TimeInterval = 300

    static func dropped(from old: Reading, to new: Reading) -> Bool {
        new.windows.contains { window in
            old.windows.contains { $0.name == window.name && $0.remaining.share - window.remaining.share >= 0.05 - 1e-9 }
        }
    }
}

extension Dashboard {
    /// Shorter for a tool that is low or dropping fast, so it doesn't run out between two checks.
    func pause(_ account: Account, saving: Bool = false) -> TimeInterval {
        // Only fresh readings count: asking again and again after a failure can get an account blocked for a while.
        let rows = tools.filter { $0.account == account && $0.state == .ok }
        // Once a tool is used up, its reset already starts a check.
        let left = rows.compactMap { $0.left(now) }.filter { $0 > 0 }
        guard !saving, let least = left.min(), least <= 0.3 || store.dropping.contains(account) else { return Pace.usual }
        return account.page == nil ? Pace.busy : Pace.busyPage
    }
}
