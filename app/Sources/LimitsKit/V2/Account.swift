import Foundation
import WebKit

/// One sign-in to a tool. Everything that is read, saved or shown belongs to an account, not to a tool.
///
/// The first account is saved under the tool's own name, as it was before a tool could have more than one.
@dynamicMemberLookup struct Account: Hashable, RawRepresentable {
    let service: Service
    /// 1 to `most`
    let number: Int

    static let most = 4

    init(_ service: Service, _ number: Int = 1) { self.service = service; self.number = number }

    init?(rawValue: String) {
        if let service = Service(rawValue: rawValue) { self.init(service); return }
        let parts = rawValue.split(separator: "#", omittingEmptySubsequences: false)
        guard parts.count == 2, let service = Service(rawValue: String(parts[0])), service.severalAccounts,
              let number = Int(parts[1]), (2...Self.most).contains(number), String(number) == parts[1] else { return nil }
        self.init(service, number)
    }

    var rawValue: String { number == 1 ? service.rawValue : "\(service.rawValue)#\(number)" }
    var first: Bool { number == 1 }

    subscript<Value>(dynamicMember path: KeyPath<Service, Value>) -> Value { service[keyPath: path] }

    /// Every account there could be
    static let all = Service.allCases.flatMap { service in (1...(service.severalAccounts ? most : 1)).map { Account(service, $0) } }

    static let claude = Account(.claude), duet = Account(.duet), codex = Account(.codex), antigravity = Account(.antigravity)
    static let gemini = Account(.gemini), muse = Account(.muse), grok = Account(.grok), copilot = Account(.copilot)
}

extension Service {
    /// Only tools with a sign-in window inside the app. The others use a command that knows one account.
    var severalAccounts: Bool { webNumber != nil }

    /// Part of the name of the web storage, so it must never change.
    fileprivate var webNumber: UInt8? {
        switch self {
        case .duet: 1
        case .gemini: 2
        case .muse: 3
        case .grok: 4
        case .claude, .codex, .antigravity, .copilot: nil
        }
    }
}

@MainActor extension Account {
    /// Cookies and sign-ins. Each further account has its own, so one never signs the other out.
    var webStore: WKWebsiteDataStore {
        guard let storage else { return .default() }
        if let open = Self.stores[storage] { return open }
        let store = WKWebsiteDataStore(forIdentifier: storage)
        Self.stores[storage] = store
        return store
    }
    /// Kept open: a store that is let go right after signing in can lose the sign-in before it is saved.
    private static var stores: [UUID: WKWebsiteDataStore] = [:]

    nonisolated var storage: UUID? {
        guard !first, let tool = service.webNumber else { return nil }
        return UUID(uuid: (0x4C, 0x69, 0x6D, 0x69, 0x74, 0x79, 0x40, 0x01, 0x80, 0x01, 0, 0, 0, 0, tool, UInt8(number)))
    }

    /// Without this, signing in again would go straight back to the same account.
    func signOut() async {
        guard !first else { return await Service.signOut(service) }
        await webStore.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast)
    }
}

@MainActor extension Prefs {
    /// "Gemini", or "Gemini Work" once the person has named the account
    func name(_ account: Account) -> String {
        if let name = accountNames[account.rawValue] { return account.short + " " + name }
        return account.first ? account.short : "\(account.short) \(account.number)"
    }

    /// Nil when it can't be used: nothing typed, or another account of the tool has it.
    func accountName(_ typed: String, for account: Account) -> String? {
        let name = String(typed.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(24)).trimmingCharacters(in: .whitespaces)
        let others = Account.all.filter { $0.service == account.service && $0 != account }.map { self.name($0) }
        guard !name.isEmpty, !others.contains(where: { $0.caseInsensitiveCompare(account.short + " " + name) == .orderedSame }) else { return nil }
        return name
    }
}
