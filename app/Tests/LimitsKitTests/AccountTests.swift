import AppKit
import SwiftUI
import Testing
import WebKit
@testable import LimitsKit

private typealias Window = LimitsKit.Window
private let work = Account(.gemini, 2)
private func file() -> URL { FileManager.default.temporaryDirectory.appending(path: "accounts-\(UUID().uuidString).json") }
private func reading(_ share: Double) throws -> Reading { try Reading([Window("Weekly", .fraction(share), Date() + 90_000)]) }

@Test func accountsAreSavedByName() {
    // The first account keeps the name every earlier version used.
    for service in Service.allCases { #expect(Account(service).rawValue == service.rawValue && Account(rawValue: service.rawValue) == Account(service)) }
    #expect(work.rawValue == "Gemini#2" && Account(rawValue: "Gemini#2") == work)
    for bad in ["Gemini#1", "Gemini#5", "Gemini#02", "Gemini#", "Gemini#2#3", "Claude#2", "Nope", "Nope#2", ""] { #expect(Account(rawValue: bad) == nil) }
    #expect(Account.all.count == 4 + 4 * Account.most && Set(Account.all.map(\.rawValue)).count == Account.all.count)
}

@Test func eachAccountHasItsOwnStorage() {
    let ids = Account.all.compactMap(\.storage)
    #expect(ids.count == 4 * 3 && Set(ids).count == ids.count)
    #expect(Account.all.filter(\.first).allSatisfy { $0.storage == nil })
    // Saved on disk under this name, so it must never change
    #expect(work.storage?.uuidString == "4C696D69-7479-4001-8001-000000000202")
}

/// Real web storage, in a tool nobody can have connected here: the test program has no bundle of its own.
@Test @MainActor func signingOutLeavesTheOtherAccount() async throws {
    let one = Account(.grok, 3), two = Account(.grok, 4)
    func cookies(_ account: Account) async -> [String] { await account.webStore.httpCookieStore.allCookies().filter { $0.name == "limity-test" }.map(\.value) }
    for (account, value) in [(one, "one"), (two, "two")] {
        let cookie = try #require(HTTPCookie(properties: [.domain: "cursor.com", .path: "/", .name: "limity-test", .value: value, .expires: Date() + 3600]))
        await account.webStore.httpCookieStore.setCookie(cookie)
    }
    var left = await [cookies(one), cookies(two)]
    #expect(left == [["one"], ["two"]], "\(left)")
    await one.signOut()
    left = await [cookies(one), cookies(two)]
    #expect(left == [[], ["two"]])
    await two.signOut()
    left = await [cookies(two)]
    #expect(left == [[]])
}

@Test @MainActor func oldDataBecomesTheFirstAccount() throws {
    let url = file(), defaults = MemoryDefaults(suiteName: "limits2.none")!
    defer { try? FileManager.default.removeItem(at: url) }
    let now = ISO8601DateFormatter().string(from: Date()), reset = ISO8601DateFormatter().string(from: Date() + 90_000)
    try Data(#"{"account":2,"services":{"Gemini":{"ready":{"_0":{"observedAt":"\#(now)","windows":[{"name":"Weekly","remaining":{"fraction":{"_0":0.5}},"resetsAt":"\#(reset)"}]}}}}}"#.utf8).write(to: url)
    defaults.set(["Claude", "Gemini"], forKey: "connected")
    let connections = Connections(defaults), store = Store(file: url)
    store.included = connections.contains
    #expect(connections.accounts == [.claude, .gemini])
    #expect(store.state(.gemini).reading?.windows.first?.remaining.share == 0.5 && store.status.index(.gemini) == 2 && store.status.index(work) == 0)
    let board = Dashboard(store: store, prefs: Prefs(defaults), history: History(file: file()))
    #expect(board.tools.map(\.id) == ["Claude", "Gemini"] && board.tools.map(\.name) == ["Claude", "Gemini"])
}

@MainActor private final class Reads { var index: [Account: Int] = [:]; var shares: [Account: Double] = [.gemini: 0.5, work: 0.9] }

@MainActor private func two(_ defaults: UserDefaults, _ url: URL, _ reads: Reads) async -> (ShellModel, Store, History) {
    let store = Store(file: url) { account, status, _ in
        reads.index[account] = status.index(account)
        guard let share = reads.shares[account] else { throw Failure.login }
        return WebResult(reading: try reading(share), account: account == work ? 3 : 1)
    }
    let connections = Connections(defaults)
    connections.add(.gemini); connections.add(work)
    store.included = connections.contains
    let history = History(file: file()), board = Dashboard(store: store, prefs: Prefs(defaults), history: history)
    store.onResult = { _, _ in board.recordHistory() }
    store.connectivity(true)
    for job in store.jobs.values { await job.value }
    let connector = Connector(store: store, connections: connections, installed: { _ in true }, window: { _ in })
    return (ShellModel(board, connections: connections, connector: connector), store, history)
}

@Test @MainActor func accountsAreReadApart() async throws {
    let url = file(), defaults = MemoryDefaults(suiteName: "limits2.none")!, reads = Reads()
    defer { try? FileManager.default.removeItem(at: url) }
    let (shell, store, history) = await two(defaults, url, reads), board = shell.dashboard
    #expect(board.tools.map(\.id) == ["Gemini", "Gemini#2"] && board.tools.map(\.name) == ["Gemini", "Gemini 2"])
    #expect(board.tools.map { $0.left(board.now) } == [0.5, 0.9] && board.averageShare == 0.7)
    #expect(history.all("Gemini").count == 1 && history.all("Gemini#2").count == 1)
    // Each remembers its own place in a Google sign-in, also after a restart.
    #expect(store.status.index(.gemini) == 1 && store.status.index(work) == 3)
    #expect(Status.load(url).index(work) == 3 && Status.load(url).index(.gemini) == 1)
    // Only one of them signs out or is hidden.
    reads.shares[work] = nil
    _ = await store.check(work)
    #expect(board.tools[1].state == .needsSignIn && board.tools[0].state == .ok)
    board.prefs.hidden = [work.rawValue]
    #expect(board.tools.map(\.id) == ["Gemini"])
    board.prefs.hidden = []
    // Forgetting one keeps the other
    await store.forget(work)
    #expect(store.state(.gemini).reading != nil && store.state(work).reading == nil && store.status.index(.gemini) == 1)
}

@Test @MainActor func alertsNameTheAccount() throws {
    let now = Dashboard.demoNow, alerts = Alerts(MemoryDefaults(suiteName: "limits2.none")!)
    func row(_ number: Int, _ name: String, _ share: Double, _ state: RowState = .ok) throws -> ToolRow {
        var row = ToolRow(id: Account(.gemini, number).rawValue, service: .gemini, name: name)
        row.number = number; row.long = try Window("Weekly", .fraction(share), now + 90_000); row.outlook = .lasts(spare: 0.1); row.state = state
        return row
    }
    let events = try alerts.review([row(1, "Gemini Personal", 0.1), row(2, "Gemini Work", 0.9)], .all, now: now)
    #expect(events.map(\.title) == ["Gemini Personal has 10% left this week"] && events[0].text.hasSuffix("Gemini Work has 90% left"))
    let out = try alerts.review([row(1, "Gemini Personal", 0.1), row(2, "Gemini Work", 0.9, .needsSignIn)], .all, now: now)
    #expect(out.map(\.title) == ["Gemini Work signed you out"])
}

@Test @MainActor func addingNamingAndRemoving() async throws {
    let url = file(), defaults = MemoryDefaults(suiteName: "limits2.none")!, reads = Reads()
    defer { try? FileManager.default.removeItem(at: url) }
    let (shell, _, _) = await two(defaults, url, reads), connector = shell.connector, prefs = shell.dashboard.prefs
    #expect(connector.accounts(.gemini) == [.gemini, work] && connector.accounts(.muse) == [.muse])
    #expect(connector.another(.gemini) == Account(.gemini, 3) && connector.another(.claude) == .claude)
    shell.connections.add(.claude)
    #expect(connector.another(.claude) == nil)
    // Names
    #expect(prefs.accountName("  Work  account ", for: work) == "Work account")
    #expect(prefs.accountName(" ", for: work) == nil && prefs.accountName(String(repeating: "a", count: 40), for: work)?.count == 24)
    prefs.accountNames[work.rawValue] = "Work"
    #expect(prefs.name(work) == "Gemini Work" && prefs.accountName("work", for: .gemini) == nil && prefs.accountName("work", for: work) == "work")
    #expect(Prefs(defaults).name(work) == "Gemini Work")
    #expect(shell.dashboard.tools.filter { $0.service == .gemini }.map(\.name) == ["Gemini", "Gemini Work"])
    #expect(ConnectStatus(work, shell).caption == "Connected, 90% left")
    // At most four
    for number in 3...4 { shell.connections.add(Account(.gemini, number)) }
    #expect(connector.another(.gemini) == nil)
    // A free place in between is used first, and a page about a removed account never shows another one.
    connector.disconnect(work)
    await connector.wait(work)
    #expect(connector.another(.gemini) == work && shell.dashboard.row("Gemini#2") == nil && shell.dashboard.row("Gemini") != nil)
}

@MainActor private final class Extension: BrowserRoute {
    var name: String? = "Chrome", connected = true, used: [Service] = []
    func use(_ service: Service, _ on: Bool) { used.append(service) }
    func open(_ page: URL) {}
}

@Test @MainActor func onlyTheFirstAccountUsesTheBrowser() async {
    let url = file(), route = Extension(), connections = Connections(MemoryDefaults(suiteName: "limits2.none")!)
    defer { try? FileManager.default.removeItem(at: url) }
    let store = Store(file: url) { _, _, _ in throw Failure.login }
    store.included = connections.contains
    store.connectivity(true)
    var opened: [Account] = []
    let connector = Connector(store: store, connections: connections, installed: { _ in true }, browser: route, window: { opened.append($0) })
    connector.connect(work)
    await connector.wait(work)
    #expect(opened == [work] && route.used.isEmpty)
    connector.disconnect(work)
    await connector.wait(work)
    #expect(route.used.isEmpty)
}

/// Set ALERT_RENDERS to a folder to save pictures of the Connect page and the pop-up with two accounts.
@Test(.enabled(if: ProcessInfo.processInfo.environment["ALERT_RENDERS"] != nil)) @MainActor func accountRenders() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["ALERT_RENDERS"]!)
    _ = NSApplication.shared
    for named in [false, true] {
        let url = file(), (shell, _, _) = await two(MemoryDefaults(suiteName: "limits2.none")!, url, Reads())
        shell.dashboard.prefs.introduced = true; shell.dashboard.prefs.welcomed = true
        if named { shell.dashboard.prefs.accountNames = ["Gemini": "Personal", "Gemini#2": "Work"] }
        for dark in [true, false] {
            shell.navigator.go(.connect)
            let window = ShellWindows(shell).make()
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.setContentSize(NSSize(width: 1008, height: 760))
            window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(200))
            let view = try #require(window.contentView?.superview), rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            try #require(rep.representation(using: .png, properties: [:])).write(to: folder.appending(path: (named ? "named" : "naming") + (dark ? "-dark.png" : "-light.png")))
        }
        try? FileManager.default.removeItem(at: url)
    }
}
