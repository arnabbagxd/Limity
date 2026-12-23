import AppKit
import Foundation
import SwiftUI
import Testing
@testable import LimitsKit

private typealias Window = LimitsKit.Window
private let day = Date(timeIntervalSince1970: 1_800_000_000)
private func scratchFile() -> URL { FileManager.default.temporaryDirectory.appending(path: "shell-\(UUID().uuidString).json") }
private func weekly(_ share: Double, _ reset: Date? = day + 90_000) throws -> Window { try Window("Weekly", .fraction(share), reset) }
private func tool(_ service: Service, _ long: Window, _ short: Window? = nil) -> ToolRow {
    var row = ToolRow(id: service.rawValue, service: service, name: service.short)
    row.long = long; row.short = short
    return row
}

/// Remembers without leaving a file in Library/Preferences.
private final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func object(forKey key: String) -> Any? { values[key] }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
}

@MainActor private final class Calls { var checks: [Service] = []; var logins = 0; var signedIn = false }

@Test @MainActor func onlyConnectedServicesAreChecked() async throws {
    let calls = Calls(), file = scratchFile()
    defer { try? FileManager.default.removeItem(at: file) }
    let store = Store(file: file) { service, _, _ in
        calls.checks.append(service)
        return try WebResult(reading: Reading([weekly(0.5)]))
    }
    let connections = Connections(ForgetfulDefaults.make())
    store.included = { connections.contains($0) }
    store.connectivity(true)
    store.refresh(all: true)
    store.clockChanged()
    #expect(store.jobs.isEmpty && calls.checks.isEmpty)

    let connector = Connector(store: store, connections: connections) { _ in calls.logins += 1 }
    connector.connect(.claude)
    await connector.wait(.claude)
    #expect(calls.checks == [.claude] && calls.logins == 0)
    #expect(connections.services == [.claude] && connector.phase(.claude) == nil)

    store.refresh(all: true)
    for job in store.jobs.values { await job.value }
    #expect(calls.checks == [.claude, .claude])
    connector.disconnect(.claude)
    store.refresh(all: true)
    #expect(store.jobs.isEmpty)
    store.connectivity(false)
}

@Test @MainActor func browserSignIn() async throws {
    let calls = Calls(), file = scratchFile()
    defer { try? FileManager.default.removeItem(at: file) }
    let store = Store(file: file) { service, _, _ in
        if service == .antigravity { throw Failure.missing }
        if !calls.signedIn { throw Failure.login }
        return try WebResult(reading: Reading([weekly(0.5)]))
    }
    let connections = Connections(ForgetfulDefaults.make())
    store.included = { connections.contains($0) }
    store.connectivity(true)
    let connector = Connector(store: store, connections: connections) { _ in
        calls.logins += 1
        if calls.logins == 1 { try await Task.sleep(for: .seconds(60)) }
        calls.signedIn = calls.logins == 3
    }
    connector.connect(.codex)
    for _ in 0..<200 where connector.phase(.codex) != .browser { try await Task.sleep(for: .milliseconds(10)) }
    #expect(connector.phase(.codex) == .browser)
    connector.cancel(.codex)
    #expect(connector.phase(.codex) == nil)

    connector.connect(.codex)
    await connector.wait(.codex)
    #expect(connector.phase(.codex) == .note("Sign-in didn’t finish") && connections.services.isEmpty)
    connector.connect(.codex)
    await connector.wait(.codex)
    #expect(connector.phase(.codex) == nil && connections.services == [.codex])
    connector.connect(.antigravity)
    await connector.wait(.antigravity)
    #expect(connector.phase(.antigravity) == .missing)
    store.connectivity(false)
}

@Test @MainActor func sampleDataNeverChecks() async {
    let calls = Calls()
    let store = Store(file: scratchFile()) { service, _, _ in calls.checks.append(service); throw Failure.web }
    store.now = day
    store.locked = true
    store.connectivity(true)
    store.refresh(all: true); store.retry(.claude); store.signIn(.gemini); store.clockChanged()
    let connector = Connector(store: store, connections: Connections(ForgetfulDefaults.make())) { _ in calls.logins += 1 }
    connector.connect(.claude)
    _ = await store.check(.claude)
    #expect(store.jobs.isEmpty && calls.checks.isEmpty && calls.logins == 0 && !store.signingIn(.gemini))
    #expect(store.now == day)
}

@Test @MainActor func storageBelongsToThisApp() {
    #expect(Status.file.path.hasSuffix("/Application Support/Limity/status.json"))
}

@Test @MainActor func connectionsPersist() {
    let defaults = MemoryDefaults(suiteName: "limits2.none")!
    #expect(Connections(defaults).services.isEmpty)
    Connections(defaults).add(.muse)
    #expect(Connections(defaults).services == [.muse])
}

@Test @MainActor func alertsOncePerPeriod() throws {
    let defaults = MemoryDefaults(suiteName: "limits2.none")!
    let alerts = Alerts(defaults)
    func review(_ alerts: Alerts, _ row: ToolRow, _ choices: Alerts.Choices = .all) -> [AlertEvent.Kind] {
        alerts.review([row], choices, now: day).map(\.kind)
    }
    #expect(try review(alerts, tool(.claude, weekly(0.5))).isEmpty)
    #expect(try review(alerts, tool(.claude, weekly(0.1)), Alerts.Choices()).isEmpty)
    #expect(try review(alerts, tool(.claude, weekly(0.1))) == [.low])
    // The reported reset drifts, the level bounces, and the app restarts
    #expect(try review(Alerts(defaults), tool(.claude, weekly(0.3, day + 90_050))).isEmpty)
    #expect(try review(alerts, tool(.claude, weekly(0.05, day + 90_050))).isEmpty)
    // Used up is its own alert, even after a low one, and also only once
    #expect(try review(alerts, tool(.claude, weekly(0))) == [.out])
    #expect(try review(alerts, tool(.claude, weekly(0))).isEmpty)
    // A second empty limit adds nothing, and the tool isn't back until both are
    let empty = try Window("5 hours", .fraction(0), day + 900), full = try Window("5 hours", .fraction(1), day + 19_000)
    #expect(try review(alerts, tool(.claude, weekly(0), empty)).isEmpty)
    #expect(try review(alerts, tool(.claude, weekly(1, day + 700_000), empty)).isEmpty)
    #expect(try review(alerts, tool(.claude, weekly(1, day + 700_000), full)) == [.back])
    #expect(try review(alerts, tool(.claude, weekly(1, day + 700_000), full)).isEmpty)
    #expect(try review(alerts, tool(.claude, weekly(0.1, day + 700_000), full)) == [.low])
    // Straight from plenty to nothing gives one alert, not two
    #expect(try review(alerts, tool(.muse, weekly(0))) == [.out])
    var stale = try tool(.grok, weekly(0.1))
    stale.state = .stale(.web, since: day)
    #expect(review(alerts, stale).isEmpty)
}

@Test @MainActor func bankAndSignOutAlerts() throws {
    let alerts = Alerts(MemoryDefaults(suiteName: "limits2.none")!)
    func review(_ row: ToolRow, _ choices: Alerts.Choices = .all) -> [AlertEvent.Kind] {
        alerts.review([row], choices, now: day).map(\.kind)
    }
    var row = try tool(.claude, weekly(0.5))
    row.bank = Bank([Grant(count: 2, end: day + 49 * 3600)], now: day)
    #expect(review(row).isEmpty)
    row.bank = Bank([Grant(count: 2, end: day + 47 * 3600)], now: day)
    #expect(review(row, Alerts.Choices(low: true)).isEmpty)
    #expect(review(row) == [.bank])
    #expect(review(row).isEmpty)

    var never = ToolRow(id: "Muse", service: .muse, name: "Muse")
    never.state = .needsSignIn
    #expect(review(never).isEmpty)
    var gemini = try tool(.gemini, weekly(0.5))
    #expect(review(gemini).isEmpty)
    gemini.state = .needsSignIn
    #expect(review(gemini) == [.signedOut])
    #expect(review(gemini).isEmpty)
    gemini.state = .ok
    _ = review(gemini)
    gemini.state = .needsSignIn
    #expect(review(gemini) == [.signedOut])
}

@Test @MainActor func alertWords() throws {
    let dashboard = Dashboard.demo(prefs: Prefs(ForgetfulDefaults.make()))
    let samples = dashboard.sampleAlerts()
    #expect(samples.map(\.title) == ["Claude has 14% left this week", "Claude is used up", "Claude is back",
                                     "Use your 2 banked resets", "Gemini signed you out"])
    #expect(samples.map(\.mood) == [.worried, .sad, .happy, .curious, .asleep])
    #expect(samples[0].text == "It may run out Thursday morning")
    #expect(samples[2].text == "Your weekly limit just reset")
    #expect(samples[3].text == "They expire Friday 25 December")
    let clock = WallClock(zone: .autoupdatingCurrent, twentyFour: false), now = dashboard.now
    var claude = try #require(dashboard.tools.first)
    claude.long = try Window("Weekly", .fraction(0), claude.long?.resetsAt)
    let muse = try #require(dashboard.tools.last)
    #expect(AlertEvent.out(claude, dashboard.tools, now, clock).text == "Back Thursday 1:30 PM. Muse has the most left")
    #expect(AlertEvent.out(claude, [claude, muse], now, clock).text == "Back Thursday 1:30 PM. Muse has 88% left")
    #expect(try AlertEvent.out(claude, [claude, tool(.muse, weekly(0.1, nil))], now, clock).text == "Back Thursday 1:30 PM")
    let short = try Window("5 hours", .fraction(0.08), now + 3600)
    let low = AlertEvent.low(claude, short, now, clock)
    #expect(low.title == "Claude has 8% left of its 5 hours" && low.text == "It resets at 11:40 AM")
    let one = try #require(Bank([Grant(count: 1, end: now + 7200, title: "Full reset")], now: now))
    #expect(AlertEvent.bank(claude, one, now + 7200, now, clock).title == "Use your banked reset")
    #expect(AlertEvent.bank(claude, one, now + 7200, now, clock).text == "It expires today at 12:40 PM")
    #expect(AlertEvent.summary([low, low]).title == "2 limits are low")
    #expect(AlertEvent.summary([low, samples[4]]) == ("2 more changes", "Claude 8% and Gemini"))
}

@Test @MainActor func alertDeck() throws {
    let prefs = Prefs(ForgetfulDefaults.make()), samples = Dashboard.demo(prefs: prefs).sampleAlerts()
    let deck = AlertDeck()
    deck.add(Array(samples.prefix(2)))
    deck.pass(5, idle: 0)
    deck.add(Array(samples.suffix(3)))
    #expect(deck.cards.count == 3 && deck.cards[2].events.count == 3 && deck.cards[2].title == "3 more changes")
    #expect(deck.cards[2].mood == .asleep)
    deck.pass(100, idle: 60)
    deck.hovered = deck.cards[2].id
    deck.pass(100, idle: 0)
    #expect(deck.cards.count == 3)
    deck.hovered = nil
    deck.pass(3, idle: 59)
    #expect(deck.cards.count == 1)
    deck.pass(5, idle: 0)
    #expect(deck.cards.isEmpty)

    deck.add(Array(samples.prefix(2)))
    let frame = NSRect(x: 1000, y: 500, width: 436, height: 292), top = frame.maxY - 12
    #expect(AlertPanel.card(at: NSPoint(x: 1200, y: top - 10), in: frame, deck.cards) == deck.cards[0].id)
    #expect(AlertPanel.card(at: NSPoint(x: 1200, y: top - 80), in: frame, deck.cards) == nil)
    #expect(AlertPanel.card(at: NSPoint(x: 1200, y: top - 100), in: frame, deck.cards) == deck.cards[1].id)
    #expect(AlertPanel.card(at: NSPoint(x: 1010, y: top - 10), in: frame, deck.cards) == nil)

    let panel = AlertPanel(prefs: prefs, screen: { nil }, open: {}).make()
    #expect(!panel.canBecomeKey && !panel.canBecomeMain && panel.styleMask.contains(.nonactivatingPanel))
}

@Test @MainActor func catColorIsSavedAndUsed() throws {
    let defaults = MemoryDefaults(suiteName: "limits2.none")!
    let prefs = Prefs(defaults)
    #expect(prefs.catColor == .orange)
    prefs.catColor = .blue
    #expect(Prefs(defaults).catColor == .blue)

    func isBlue(_ image: NSImage?, _ x: CGFloat, _ y: CGFloat) throws -> Bool {
        let rep = try NSBitmapImageRep(cgImage: #require(image?.cgImage(forProposedRect: nil, context: nil, hints: nil)))
        let pixel = try #require(rep.colorAt(x: Int(x * CGFloat(rep.pixelsWide)), y: Int(y * CGFloat(rep.pixelsHigh)))?.usingColorSpace(.sRGB))
// Exact values depend on the display's colour profile.
        return pixel.blueComponent > 0.9 && pixel.redComponent < 0.7
    }
    #expect(try isBlue(DockIcon.image(prefs.catColor), 0.5, 0.15))
    #expect(try !isBlue(DockIcon.image(.orange), 0.5, 0.15))
    let deck = AlertDeck()
    deck.add(Array(Dashboard.demo(prefs: prefs).sampleAlerts().prefix(1)))
    let stack = ImageRenderer(content: AlertStack(deck: deck, prefs: prefs).frame(width: 436, height: 292))
    #expect(try isBlue(stack.nsImage, 60 / 436, 28 / 292))
}

@Test @MainActor func oneRefillIsNoticed() throws {
    var refills = Refills()
    #expect(try !refills.found(in: [tool(.claude, weekly(0.1)), tool(.muse, weekly(0.9))]))
    #expect(try !refills.found(in: [tool(.claude, weekly(0.05)), tool(.muse, weekly(0.95))]))
    #expect(try refills.found(in: [tool(.claude, weekly(1)), tool(.muse, weekly(0.95))]))
    #expect(try !refills.found(in: [tool(.claude, weekly(1)), tool(.muse, weekly(0.95))]))
}

@Test @MainActor func menuBarStatus() {
    let dashboard = Dashboard.demo(prefs: Prefs(ForgetfulDefaults.make()))
    #expect(MenuBarStatus(dashboard).text == "61%")
    #expect(MenuBarStatus(dashboard).label == "61% left across all tools")
    dashboard.prefs.mode = .lowest
    #expect(MenuBarStatus(dashboard).label == "14% left on Claude, the lowest tool")
    dashboard.prefs.mode = .one
    dashboard.prefs.chosen = Service.codex.rawValue
    #expect(MenuBarStatus(dashboard).label == "71% left on ChatGPT")
    dashboard.prefs.showCat = false
    #expect(!MenuBarStatus(dashboard).showsCat)
    dashboard.prefs.showPercent = false
    #expect(MenuBarStatus(dashboard).showsCat && MenuBarStatus(dashboard).text.isEmpty)
    dashboard.prefs.hidden = Set(Service.allCases.map(\.rawValue))
    #expect(MenuBarStatus(dashboard).label == "Limity, no usage read yet")
}

/// Set SHELL_RENDERS to a folder to save pictures of every window.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SHELL_RENDERS"] != nil)) @MainActor func shellRenders() async throws {
    let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHELL_RENDERS"]!)
    _ = NSApplication.shared
    for dark in [false, true] {
        let dashboard = Dashboard.demo(prefs: Prefs(ForgetfulDefaults.make()))
        dashboard.prefs.chosen = Service.codex.rawValue
        dashboard.store.locked = true
        dashboard.store.connectivity(true)
        let some = Connections(ForgetfulDefaults.make())
        for service in [Service.claude, .codex, .gemini, .muse] { some.add(service) }
        let shell = ShellModel(dashboard, connections: some), fresh = ShellModel(dashboard)
        let windows = ShellWindows(shell)
        func save(_ window: NSWindow, _ name: String) async throws {
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(150))
            let view = try #require(window.contentView?.superview)
            let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            try #require(rep.representation(using: .png, properties: [:]))
                .write(to: folder.appending(path: name + (dark ? "-dark.png" : "-light.png")))
        }
        func bare(_ view: some View, _ height: CGFloat?) -> NSWindow {
            let hosting = NSHostingView(rootView: view)
            let size = NSSize(width: 520, height: height ?? hosting.fittingSize.height)
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = hosting
            return window
        }
        try await save(windows.make(.main), "main")
        let narrow = windows.make(.main)
        narrow.setContentSize(NSSize(width: 640, height: 600))
        try await save(narrow, "main-narrow")
        try await save(windows.make(.settings), "settings")
        try await save(windows.make(.connect), "connect")
        let board = VStack(spacing: 16) {
            ForEach(Array(dashboard.sampleAlerts().enumerated()), id: \.offset) { index, event in
                AlertCard(card: AlertDeck.Card(events: [event]), color: .orange, hovered: index == 1)
            }
        }.padding(40).frame(width: 520).background(Theme.desktop)
        try await save(bare(board, nil), "alerts")
        dashboard.prefs.mode = .one
        try await save(bare(SettingsView(dashboard: dashboard, shell: shell), 1160), "settings-all")
        try await save(bare(ConnectView(dashboard: dashboard, shell: fresh), nil), "first-launch")
        fresh.connector.connect(.gemini)
        try await save(bare(ConnectView(dashboard: dashboard, shell: fresh, showAll: true), nil), "first-launch-all")
    }
}

/// Controls drawn in the title bar must still get the clicks.
@Test @MainActor func titleBarPassesClicks() throws {
    _ = NSApplication.shared
    let window = ShellWindows(ShellModel(Dashboard.demo(prefs: Prefs(ForgetfulDefaults.make())))).make(.main)
    let content = NSHostingView(rootView: Button("Everything") {}.frame(maxWidth: .infinity, maxHeight: .infinity))
    content.safeAreaRegions = []
    window.contentView = content
    window.layoutIfNeeded()
    let frame = try #require(content.superview)
    let light = try #require(window.standardWindowButton(.closeButton))
    #expect(frame.bounds.maxY - light.convert(light.bounds, to: nil).midY == 26)
    for x in [400.0, 760] {
        for y in [10.0, 26, 44] {
            let hit = frame.hitTest(NSPoint(x: x, y: frame.bounds.height - y))
            #expect(hit === content || hit?.isDescendant(of: content) == true, "\(x) \(y) \(String(describing: hit))")
        }
    }
}

/// Runs the sample data app inside the test, so it briefly adds a menu bar item.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SHELL_RENDERS"] != nil)) @MainActor func sampleApp() async throws {
    _ = NSApplication.shared
    let app = App(arguments: [appName, "--demo"])
    app.applicationDidFinishLaunching(Notification(name: NSApplication.didFinishLaunchingNotification))
    defer { NSStatusBar.system.removeStatusItem(app.item) }
    let button = try #require(app.item.button)
    #expect(button.title == " 61%" && button.image != nil)
    #expect(button.accessibilityLabel() == "61% left across all tools")
    app.dashboard.prefs.mode = .lowest
    app.dashboard.prefs.showCat = false
    try await Task.sleep(for: .milliseconds(100))
    #expect(button.title == "14%" && button.image == nil)

    app.windows.show(.settings)
    #expect(NSApp.activationPolicy() == .regular)
    #expect(NSApp.applicationIconImage != nil)
    app.windows.show(.connect)
    app.windows.close(.settings)
    #expect(NSApp.activationPolicy() == .regular)
    app.windows.close(.connect)
    #expect(NSApp.activationPolicy() == .accessory)
    let keys = NSApp.mainMenu?.items.flatMap { $0.submenu?.items ?? [] }.map(\.keyEquivalent) ?? []
    #expect([",", "r", "w", "q", "c", "v"].allSatisfy(keys.contains))
}
