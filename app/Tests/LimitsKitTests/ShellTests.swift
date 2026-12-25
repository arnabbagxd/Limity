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
final class MemoryDefaults: UserDefaults {
    private var values: [String: Any] = [:]
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
    override func object(forKey key: String) -> Any? { values[key] }
    override func string(forKey key: String) -> String? { values[key] as? String }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func stringArray(forKey key: String) -> [String]? { values[key] as? [String] }
}

@MainActor private final class Calls { var checks: [Account] = []; var logins = 0; var signedIn = false }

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
    #expect(connections.accounts == [.claude] && connector.phase(.claude) == nil)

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
    #expect(connector.phase(.codex) == .note("Sign-in didn’t finish") && connections.accounts.isEmpty)
    connector.connect(.codex)
    await connector.wait(.codex)
    #expect(connector.phase(.codex) == nil && connections.accounts == [.codex])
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
    #expect(Connections(defaults).accounts.isEmpty)
    Connections(defaults).add(.muse)
    #expect(Connections(defaults).accounts == [.muse])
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
    // Refilled before its reset date, it counts as new
    #expect(try review(alerts, tool(.claude, weekly(0, day + 700_000), full)) == [.out])
    #expect(try review(alerts, tool(.claude, weekly(1, day + 700_000), full)) == [.back])
    #expect(try review(alerts, tool(.claude, weekly(0.1, day + 700_000), full)) == [.low])
    #expect(try review(alerts, tool(.claude, weekly(0, day + 700_000), full)) == [.out])
    #expect(try review(alerts, tool(.claude, weekly(1, day + 700_000), full)) == [.back])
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
    #expect(samples[0].text == "It may run out Thursday morning. Muse has the most left, 88%")
    #expect(samples[0].instead == .muse && samples[2].instead == nil)
    #expect(samples[2].text == "Your weekly limit just reset")
    #expect(samples[3].text == "They expire Friday 25 December")
    let clock = WallClock(zone: .autoupdatingCurrent, twentyFour: false), now = dashboard.now
    var claude = try #require(dashboard.tools.first)
    claude.long = try Window("Weekly", .fraction(0), claude.long?.resetsAt)
    let muse = try #require(dashboard.tools.last)
    #expect(AlertEvent.out(claude, dashboard.tools, now, clock).text == "Back Thursday 1:30 PM. Muse has the most left, 88%")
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
    // The size of a macOS notification, with one line of text and with two
    #expect(AlertPanel.size == NSSize(width: 344, height: 58))
    #expect(deck.cards.map(\.height) == [74, 74])
    #expect(AlertDeck.Card(events: [samples[2]]).height == 58)
    let frame = NSRect(x: 1000, y: 500, width: 384, height: 281), top = frame.maxY - AlertPanel.inset.top
    func hit(_ x: CGFloat, _ down: CGFloat) -> UUID? { AlertPanel.card(at: NSPoint(x: x, y: top - down), in: frame, deck.cards) }
    #expect(hit(1200, 10) == deck.cards[0].id && hit(1200, 73) == deck.cards[0].id)
    #expect(hit(1200, 78) == nil && hit(1200, -2) == nil && hit(1200, 158) == nil)
    #expect(hit(1200, 83) == deck.cards[1].id && hit(1200, 155) == deck.cards[1].id)
    #expect(hit(1010, 10) == nil && hit(1375, 10) == nil)

    let panel = AlertPanel(prefs: prefs, screen: { nil }, open: { _ in }).make()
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
    let stack = ImageRenderer(content: AlertStack(deck: deck, prefs: prefs).frame(width: 384, height: 281))
    #expect(try isBlue(stack.nsImage, 53 / 384, 34 / 281))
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
    dashboard.prefs.mode = .average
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

@Test @MainActor func oneToolShowsItsLogo() throws {
    let dashboard = Dashboard.demo(prefs: Prefs(ForgetfulDefaults.make())), prefs = dashboard.prefs
    prefs.chosen = Service.codex.rawValue
    for mode in [MenuBarMode.average, .lowest] {
        prefs.mode = mode
        #expect(MenuBarStatus(dashboard).mark == nil)
    }
    prefs.mode = .one
    #expect(MenuBarStatus(dashboard).mark == .codex)
    // A choice that is gone falls back to the tool the number comes from.
    prefs.chosen = "gone"
    let first = try #require(dashboard.tools.first { $0.counts && $0.left(dashboard.now) != nil })
    #expect(MenuBarStatus(dashboard).mark == first.service && MenuBarStatus(dashboard).label.hasSuffix(" on " + first.name))
    prefs.hidden = Set(Service.allCases.map(\.rawValue))
    #expect(MenuBarStatus(dashboard).mark == nil && MenuBarStatus(dashboard).showsCat)
}

/// macOS turns the tile black in the Dark icon style when the light edge is thinner than a pixel, as it once was at 64 and 128 pixels.
@Test func appIconHasALightEdgeAtEverySize() throws {
    let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Assets/AppIcon.icns").standardizedFileURL
    let reps = try #require(NSImage(contentsOf: file)).representations.compactMap { $0 as? NSBitmapImageRep }
    #expect(Set(reps.map(\.pixelsWide)) == [64, 128, 256, 512, 1024])
    for rep in reps {
        let side = rep.pixelsWide, margin = (side - Int((Double(side) * 824 / 1024 / 2).rounded(.up)) * 2) / 2
        // Halfway down the left side, above which nothing but the background and its edge is drawn
        func blue(_ x: Int) throws -> CGFloat { try #require(rep.colorAt(x: x, y: side / 2)).blueComponent }
        let edge = try blue(margin), inside = try blue(margin + max(2, side / 32))
        #expect(edge - inside > 0.15, "\(side) pixels")
    }
}

@Test @MainActor func dockChoiceIsSaved() {
    let defaults = MemoryDefaults(suiteName: "limits2.none")!
    #expect(Prefs(defaults).showInDock)
    Prefs(defaults).showInDock = false
    #expect(!Prefs(defaults).showInDock)
}

@Test @MainActor func lookIsSaved() {
    let defaults = MemoryDefaults(suiteName: "limits2.none")!
    #expect(Prefs(defaults).look == .mac)
    for look in [Look.dark, .light, .mac] {
        Prefs(defaults).look = look
        #expect(Prefs(defaults).look == look)
    }
    defaults.set("Sepia", forKey: "look")
    #expect(Prefs(defaults).look == .mac)
}

/// Set SHELL_RENDERS to a folder to save pictures of every window.
@Test(.enabled(if: ProcessInfo.processInfo.environment["SHELL_RENDERS"] != nil)) @MainActor func shellRenders() async throws {
    let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["SHELL_RENDERS"]!)
    _ = NSApplication.shared
    for dark in [false, true] {
        let dashboard = Dashboard.demo(prefs: Prefs(ForgetfulDefaults.make()))
        dashboard.prefs.chosen = Service.codex.rawValue
        dashboard.prefs.look = dark ? .dark : .light
        dashboard.store.locked = true
        dashboard.store.connectivity(true)
        let some = Connections(ForgetfulDefaults.make())
        for service in [Account.claude, .codex, .gemini, .muse] { some.add(service) }
        let shell = ShellModel(dashboard, connections: some), fresh = ShellModel(dashboard)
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
            let size = NSSize(width: max(520, hosting.fittingSize.width), height: height ?? hosting.fittingSize.height)
            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = hosting
            return window
        }
        dashboard.prefs.introduced = true; dashboard.prefs.toldAboutUsage = true
        dashboard.open = Service.claude.rawValue
        // Not kept, because it would also decide whether the test app is in the Dock
        let window = ShellWindows(shell).make()
        // Not limited by the screen of this Mac
        window.setContentSize(ShellWindows.ideal)
        for (name, screen) in [("overview", Screen.overview), ("tool", .tool(Service.claude.rawValue)), ("connect", .connect),
                               ("settings", .settings), ("welcome", .welcome), ("add", .addTool(nil))] {
            shell.navigator.go(screen)
            try await save(window, name)
        }
        shell.navigator.go(.overview)
        window.setContentSize(ShellWindows.least)
        try await save(window, "overview-least")
        dashboard.open = nil
        dashboard.prefs.byHand = (1...8).map { index in
            let share = Double(index) / 10, period: HandTool.Period = index == 2 ? .hours : .month
            return HandTool(id: "hand\(index)", name: index == 1 ? "Perplexity" : "Tool \(index)", library: index == 1 ? "perplexity" : nil,
                            period: period, left: share, setAt: dashboard.now - 86400, resetsAt: dashboard.now + 777_600)
        }
        shell.navigator.go(.tool("hand8"))
        try await save(window, "long-least")
        shell.navigator.go(.overview)
        try await save(window, "long-overview-least")
        window.setContentSize(ShellWindows.ideal)
        try await save(window, "long-overview")
        dashboard.prefs.byHand = Array(dashboard.prefs.byHand.prefix(2))
        dashboard.prefs.hidden = Set(Service.allCases.map(\.rawValue))
        try await save(window, "hand-only")
        dashboard.prefs.byHand = []
        dashboard.prefs.hidden = []
        dashboard.open = nil
        let board = VStack(spacing: 16) {
            ForEach(Array(dashboard.sampleAlerts().enumerated()), id: \.offset) { index, event in
                AlertCard(card: AlertDeck.Card(events: [event]), color: .orange, hovered: index == 1)
            }
        }.padding(40).frame(width: 520).background(Theme.desktop)
        try await save(bare(board, nil), "alerts")
        try await save(bare(SettingsPage(shell: shell), 1256), "settings-average")
        dashboard.prefs.mode = .one
        try await save(bare(SettingsPage(shell: shell), 1256), "settings-all")
        try await save(bare(logoBoard, nil), "menu-logos")
        try await save(bare(ConnectPage(shell: fresh), nil), "first-launch")
        fresh.connector.connect(.gemini)
        try await save(bare(ConnectPage(shell: fresh), nil), "first-launch-all")
    }
}

/// Every menu bar logo at 1x and 2x, enlarged eight times, on a tile the size of the image.
@MainActor private var logoBoard: some View {
    VStack(spacing: 8) {
        ForEach([1, 2], id: \.self) { scale in
            HStack(spacing: 8) {
                ForEach(Service.allCases, id: \.self) { service in
                    Image(nsImage: enlarged(LogoImage.image(service), scale)).interpolation(.none).resizable()
                        .renderingMode(.template).foregroundStyle(Theme.primary)
                        .frame(width: 144, height: 144).background(Theme.control)
                }
            }
        }
    }.padding(16).frame(width: 1088).background(Theme.window)
}

@MainActor private func enlarged(_ image: NSImage, _ scale: Int) -> NSImage {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 18 * scale, pixelsHigh: 18 * scale, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = image.size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(origin: .zero, size: image.size))
    NSGraphicsContext.restoreGraphicsState()
    let result = NSImage(size: image.size)
    result.addRepresentation(rep)
    return result
}

/// Controls drawn in the title bar must still get the clicks.
@Test @MainActor func titleBarPassesClicks() throws {
    _ = NSApplication.shared
    let window = ShellWindows(ShellModel(Dashboard.demo(prefs: Prefs(ForgetfulDefaults.make())))).make()
    let content = NSHostingView(rootView: Button("Everything") {}.frame(maxWidth: .infinity, maxHeight: .infinity))
    content.safeAreaRegions = []
    window.contentView = content
    window.layoutIfNeeded()
    let frame = try #require(content.superview)
    let light = try #require(window.standardWindowButton(.closeButton))
    #expect(frame.bounds.maxY - light.convert(light.bounds, to: nil).midY == 26)
    for x in [400.0, 700, 960] {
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

    // One tool shows its logo, and no late frame of the cat replaces it.
    app.dashboard.prefs.showCat = true
    try await Task.sleep(for: .milliseconds(100))
    let cat = button.image
    #expect(cat?.size == Cat.size)
    app.dashboard.prefs.chosen = Service.codex.rawValue
    app.dashboard.prefs.mode = .one
    for _ in 1...6 {
        try await Task.sleep(for: .milliseconds(100))
        #expect(button.image === LogoImage.image(.codex))
    }
    #expect(button.title == " 71%" && button.accessibilityLabel() == "71% left on ChatGPT")
    app.dashboard.prefs.chosen = Service.claude.rawValue
    try await Task.sleep(for: .milliseconds(50))
    #expect(button.image === LogoImage.image(.claude))
    app.dashboard.prefs.mode = .average
    try await Task.sleep(for: .milliseconds(20))
    #expect(button.image?.size == Cat.size && button.title == " 61%")

    // Out of the Dock, the window still opens and the usual keys work.
    app.dashboard.prefs.showInDock = false
    app.windows.show(.overview)
    #expect(NSApp.activationPolicy() == .accessory)
    let plain = try #require(app.windows.window)
    #expect(plain.isVisible)
    func press(_ key: String) throws {
        NSApp.sendEvent(try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                                                      windowNumber: plain.windowNumber, context: nil, characters: key,
                                                      charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0)))
    }
    try press(",")
    #expect(app.shell.navigator.screen == .settings && app.windows.window === plain)
    app.windows.close()
    #expect(app.windows.window == nil && NSApp.activationPolicy() == .accessory)

    // With the choice on, the app is in the Dock while a window is open, and leaves as soon as it is turned off.
    app.dashboard.prefs.showInDock = true
    try await Task.sleep(for: .milliseconds(50))
    #expect(NSApp.activationPolicy() == .accessory)
    // Joining the Dock drops the icon set before, so it has to be set again.
    let stale = NSImage(size: NSSize(width: 7, height: 7))
    NSApp.applicationIconImage = stale
    app.windows.show(.settings)
    #expect(NSApp.activationPolicy() == .regular)
    #expect(NSApp.applicationIconImage.size == DockIcon.image(.orange)?.size)
    let window = try #require(app.windows.window)
    app.windows.show(.connect)
    #expect(app.windows.window === window)
    // Minimized, it stays in the Dock. Clicking the icon there brings it back.
    window.miniaturize(nil)
    for _ in 1...30 where !window.isMiniaturized { try await Task.sleep(for: .milliseconds(100)) }
    #expect(window.isMiniaturized && NSApp.activationPolicy() == .regular)
    _ = app.applicationShouldHandleReopen(NSApp, hasVisibleWindows: false)
    for _ in 1...30 where window.isMiniaturized { try await Task.sleep(for: .milliseconds(100)) }
    #expect(!window.isMiniaturized && window.isVisible && app.windows.window === window)
    // A sign-in window keeps the app in the Dock after ours is closed.
    let signIn = NSWindow(contentRect: NSRect(x: -9000, y: -9000, width: 200, height: 200), styleMask: [.titled, .closable], backing: .buffered, defer: false)
    signIn.isReleasedWhenClosed = false
    signIn.orderFrontRegardless()
    app.windows.close()
    #expect(app.windows.window == nil && NSApp.activationPolicy() == .regular)
    signIn.close()
    #expect(NSApp.activationPolicy() == .accessory)
    app.windows.show(.settings)
    #expect(NSApp.activationPolicy() == .regular)
    app.dashboard.prefs.showInDock = false
    try await Task.sleep(for: .milliseconds(50))
    #expect(NSApp.activationPolicy() == .accessory && app.windows.window?.isVisible == true)
    app.windows.close()
    let quit = NSApp.mainMenu?.items.first?.submenu?.items.last
    #expect(quit?.keyEquivalent == "q" && quit?.action == #selector(NSApplication.terminate))
    let keys = NSApp.mainMenu?.items.flatMap { $0.submenu?.items ?? [] }.map(\.keyEquivalent) ?? []
    #expect([",", "r", "w", "q", "c", "v"].allSatisfy(keys.contains))
}

// MARK: One window

@MainActor private func sample() -> ShellModel { ShellModel(Dashboard.demo(prefs: Prefs(ForgetfulDefaults.make()))) }
private func hand(_ id: String, _ left: Double, resets: Double = 86400, period: HandTool.Period = .week) -> HandTool {
    let now = Date(timeIntervalSince1970: 1_798_000_000)
    return HandTool(id: id, name: "Tool " + id, period: period, left: left, setAt: now, resetsAt: now + resets)
}

@Test @MainActor func sidebarNumbers() throws {
    let dashboard = sample().dashboard
    #expect(dashboard.sidebarTools.map { $0.name + " " + $0.number }
        == ["Claude 14%", "ChatGPT 71%", "Gemini 53%", "Claude Duet 82%", "Grok Bot 59%", "Muse 88%"])
    #expect(dashboard.sidebarTools.map(\.low) == [true, false, false, false, false, false])
    // The title says how much is left, so Overview has no number.
    #expect(dashboard.sidebarOverview.number.isEmpty && dashboard.sidebarOverview.sentence == "Overview")
    // The menu bar's choice, sorting, filters and tools typed by hand change none of this.
    dashboard.prefs.mode = .lowest
    dashboard.filter = .daily
    dashboard.move(Service.duet.rawValue, to: 0)
    var due = hand("due", 0.9); due.resetsAt = dashboard.now - 60
    var low = hand("low", 0.2); low.resetsAt = dashboard.now + 86400
    dashboard.prefs.byHand = [low, due]
    #expect(dashboard.sidebarOverview.number.isEmpty)
    #expect(dashboard.sidebarTools.map(\.name).prefix(2) == ["Claude", "ChatGPT"])
    let typed = dashboard.sidebarTools.suffix(2)
    #expect(typed.map(\.number) == ["20%", "–"] && typed.map(\.low) == [true, false])
    #expect(typed.map(\.sentence) == ["Tool low, entered by you, 20% left", "Tool due, entered by you, needs updating"])
}

@Test @MainActor func sidebarWithoutNumbers() throws {
    let base = sample().dashboard
    var rows = base.tools
    rows[0].state = .needsSignIn
    let one = Dashboard(store: base.store, prefs: .scratch(), history: base.history, demo: [rows[0]])
    #expect(one.sidebarTools.map(\.sentence) == ["Claude, no number"] && one.sidebarTools[0].number == "–")
    #expect(one.sidebarOverview.number.isEmpty && one.sidebarOverview.sentence == "Overview")
    let some = Dashboard(store: base.store, prefs: .scratch(), history: base.history, demo: rows)
    #expect(some.total == "71% left across 5 of your 6 AI tools")
}

@Test @MainActor func alertsOpenTheTool() {
    let dashboard = sample().dashboard, events = dashboard.sampleAlerts()
    #expect(dashboard.screen(for: [events[0]]) == .tool(Service.claude.rawValue))
    #expect(dashboard.screen(for: [events[4]]) == .tool(Service.gemini.rawValue))
    #expect(dashboard.screen(for: [events[0], events[4]]) == .overview)
    #expect(dashboard.screen(for: []) == .overview)
}

@Test @MainActor func windowRemembersItsFrame() {
    _ = NSApplication.shared
    let name = "Test " + UUID().uuidString
    defer { UserDefaults.standard.removeObject(forKey: "NSWindow Frame " + name) }
    let first = ShellWindows(sample(), frameName: name).make()
    #expect(first.contentMinSize == ShellWindows.least)
    // On the screen in use: a window that was never shown can't be remembered on another one.
    let corner = NSScreen.main?.visibleFrame.origin ?? .zero
    first.setFrame(NSRect(x: corner.x + 60, y: corner.y + 90, width: 800, height: 520), display: false)
    let frame = first.frame
    first.saveFrame(usingName: name)
    first.setFrameAutosaveName("")
    let second = ShellWindows(sample(), frameName: name).make()
    #expect(second.frame == frame)
    second.setFrameAutosaveName("")
}

/// The whole window with its real sidebar, off the screen.
@MainActor private func rootWindow(_ shell: ShellModel) -> NSWindow {
    _ = NSApplication.shared
    let window = HiddenWindow(contentRect: NSRect(x: -9000, y: -9000, width: 1008, height: 860), styleMask: [.titled, .fullSizeContentView],
                              backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    let hosting = NSHostingView(rootView: ShellRoot(shell: shell).modifier(Clickable()))
    hosting.safeAreaRegions = []
    window.contentView = hosting
    window.setContentSize(ShellWindows.ideal)
    window.alphaValue = 0
    window.setFrameOrigin(NSPoint(x: -9000, y: -9000))
    window.orderFrontRegardless()
    return window
}

extension PopoverStage {
@MainActor @Suite(.serialized) struct SidebarStageTests {
    private func settle() async { try? await Task.sleep(for: .milliseconds(500)) }
    private func click(_ window: NSWindow, _ x: CGFloat, _ y: CGFloat) async {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            NSApp.sendEvent(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: 860 - y), modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!)
        }
        await settle()
    }
    private func arrow(_ window: NSWindow, down: Bool) async {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            let text = down ? "\u{F701}" : "\u{F700}"
            NSApp.sendEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [.function, .numericPad],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, characters: text,
                charactersIgnoringModifiers: text, isARepeat: false, keyCode: down ? 125 : 126)!)
        }
        await settle()
    }

    @Test func clicksAndArrows() async {
        let shell = sample(), window = rootWindow(shell), navigator = shell.navigator
        shell.dashboard.prefs.introduced = true; shell.dashboard.prefs.toldAboutUsage = true
        window.makeKey()
        await settle()
        await click(window, 80, 220)
        #expect(navigator.screen == .tool(Service.codex.rawValue))
        await arrow(window, down: false)
        #expect(navigator.screen == .tool(Service.claude.rawValue))
        await arrow(window, down: false)
        await arrow(window, down: false)
        #expect(navigator.screen == .overview)
        await click(window, 80, 798)
        #expect(navigator.screen == .connect)
        await arrow(window, down: true)
        #expect(navigator.screen == .settings)
        await arrow(window, down: true)
        #expect(navigator.screen == .settings)
        await click(window, 80, 112)
        #expect(navigator.screen == .overview)
        // "Add a tool" after six rows of 72
        await click(window, 300, 166 + ActivityStrip.height + 6 * 72 + 22)
        #expect(navigator.screen == .connect)
        window.close()
    }

    @Test func missingToolFallsBack() async {
        let shell = sample(), window = rootWindow(shell), navigator = shell.navigator
        await settle()
        navigator.go(.tool("gone"))
        await settle()
        #expect(navigator.screen == .overview)
        shell.dashboard.prefs.byHand = [hand("mine", 0.5)]
        navigator.go(.tool("mine"))
        await settle()
        #expect(navigator.screen == .tool("mine"))
        shell.dashboard.prefs.byHand = []
        await settle()
        #expect(navigator.screen == .overview)
        window.close()
    }

    @Test func welcomeIsShownOnce() async {
        let shell = sample(), prefs = shell.dashboard.prefs
        shell.navigator.go(.welcome)
        let window = rootWindow(shell)
        await settle()
        #expect(!prefs.welcomed)
        // Connecting a first tool is still part of it, also when typing one in
        for screen in [Screen.connect, .addTool(nil), .connect] {
            shell.navigator.go(screen)
            await settle()
            #expect(!prefs.welcomed)
        }
        shell.navigator.go(.overview)
        await settle()
        #expect(prefs.welcomed)
        window.close()
    }

    @Test func handToolsAloneAreListed() async {
        let shell = sample(), dashboard = shell.dashboard
        dashboard.prefs.introduced = true; dashboard.prefs.toldAboutUsage = true
        dashboard.prefs.hidden = Set(Service.allCases.map(\.rawValue))
        dashboard.prefs.byHand = [hand("mine", 0.5, resets: 9e6)]
        let window = rootWindow(shell)
        window.makeKey()
        await settle()
        // Its own "Update" button is at the right end of the first row.
        await click(window, 960, 201)
        #expect(shell.navigator.screen == .addTool("mine"))
        window.close()
    }
}
}

// MARK: Dragging the sidebar's tools

@Test @MainActor func sidebarFollowsMyOrder() {
    let dashboard = sample().dashboard, prefs = dashboard.prefs
    func names() -> [String] { dashboard.sidebarTools.map(\.name) }
    let usual = names(), sorted = dashboard.items.map(\.id)
    prefs.byHand = [hand("a", 0.5), hand("b", 0.5)]
    #expect(names() == usual + ["Tool a", "Tool b"])
    // Moving one here saves the order and leaves the Overview as it was.
    dashboard.arrange("b", to: 1)
    #expect(names() == [usual[0], "Tool b"] + usual[1...] + ["Tool a"])
    #expect(prefs.sort == .least && dashboard.items.map(\.id) == sorted + ["a", "b"])
    prefs.sort = .mine
    #expect(dashboard.items.map(\.name) == names())
    // The Overview's own rows move the sidebar too, and a filter there hides nothing here.
    dashboard.move("a", to: 0)
    dashboard.filter = .hourly
    #expect(names() == ["Tool a", usual[0], "Tool b"] + usual[1...])
    dashboard.filter = .all
    // A hidden tool and one without a row right now keep their places.
    prefs.order.insert("AntigravityGemini", at: 2)
    prefs.hidden = [Service.claude.rawValue]
    dashboard.arrange("b", to: 0)
    #expect(names() == ["Tool b", "Tool a"] + usual[1...] && prefs.order[1...2] == ["Claude", "AntigravityGemini"])
    prefs.hidden = []
    #expect(names() == ["Tool b", usual[0], "Tool a"] + usual[1...] && Set(prefs.order).count == prefs.order.count)
    // New tools come last, in the usual order.
    prefs.order = ["b", Service.muse.rawValue]
    #expect(names() == ["Tool b", "Muse"] + usual.filter { $0 != "Muse" } + ["Tool a"])
    #expect(dashboard.items.map(\.name) == names())
    // Moves that lead nowhere change nothing.
    let order = prefs.order
    dashboard.arrange("b", to: 0); dashboard.arrange("b", to: 99); dashboard.arrange("gone", to: 1)
    #expect(prefs.order == order)
}

extension PopoverStage.SidebarStageTests {
    /// The middle of a row under "Your tools"
    private func y(_ row: Int) -> CGFloat { 186 + 34 * CGFloat(row) }
    private func mouse(_ window: NSWindow, _ type: NSEvent.EventType, _ y: CGFloat) async {
        NSApp.sendEvent(NSEvent.mouseEvent(with: type, location: CGPoint(x: 80, y: window.frame.height - y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0,
            clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!)
        try? await Task.sleep(for: .milliseconds(40))
    }
    private func drag(_ window: NSWindow, _ from: CGFloat, _ to: CGFloat) async {
        await mouse(window, .leftMouseDown, from)
        for step in 1...8 { await mouse(window, .leftMouseDragged, from + (to - from) * CGFloat(step) / 8) }
        await settle()
    }
    private func key(_ window: NSWindow, _ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = []) async {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            NSApp.sendEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags,
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, characters: text,
                charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!)
        }
        await settle()
    }

    /// Set SHELL_RENDERS to a folder to save a picture of the row on its way.
    @Test(arguments: [true, false]) func dragReordersTools(dark: Bool) async throws {
        let shell = sample(), dashboard = shell.dashboard, window = rootWindow(shell), prefs = dashboard.prefs
        prefs.introduced = true; prefs.toldAboutUsage = true
        prefs.byHand = [hand("mine", 0.5, resets: 9e6)]
        prefs.look = dark ? .dark : .light
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        await settle()
        let before = dashboard.sidebarTools.map(\.tool), overview = dashboard.items.map(\.id), frame = window.frame
        await drag(window, y(0), y(2) + 6)
        if let folder = ProcessInfo.processInfo.environment["SHELL_RENDERS"] {
            let view = try #require(window.contentView?.superview), image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            try image.representation(using: .png, properties: [:])?
                .write(to: URL(filePath: folder).appending(path: "sidebar-drag-" + (dark ? "dark.png" : "light.png")))
        }
        #expect(dashboard.sidebarTools.map(\.tool) == before && prefs.order.isEmpty)
        await mouse(window, .leftMouseUp, y(2) + 6)
        await settle()
        #expect(prefs.order == [before[1], before[2], before[0]] + before[3...])
        #expect(dashboard.sidebarTools.map(\.tool) == prefs.order)
        // Nothing opened, the window stayed put and the Overview is still sorted by least left.
        #expect(shell.navigator.screen == .overview && window.frame == frame)
        #expect(prefs.sort == .least && dashboard.items.map(\.id) == overview)
        // The one typed in by hand is last, and moves like the others.
        await drag(window, y(6), y(0) - 90)
        await mouse(window, .leftMouseUp, y(0) - 90)
        await settle()
        #expect(prefs.order.first == "mine" && Set(prefs.order) == Set(before) && prefs.order.count == before.count)
        window.close()
    }

    @Test func smallMovementStillOpens() async {
        let shell = sample(), window = rootWindow(shell)
        shell.dashboard.prefs.introduced = true; shell.dashboard.prefs.toldAboutUsage = true
        await settle()
        await mouse(window, .leftMouseDown, y(1))
        await mouse(window, .leftMouseDragged, y(1) + 2)
        await mouse(window, .leftMouseUp, y(1) + 2)
        await settle()
        #expect(shell.navigator.screen == .tool(Service.codex.rawValue) && shell.dashboard.prefs.order.isEmpty)
        window.close()
    }

    @Test func escapeCancelsSidebarDrag() async {
        let shell = sample(), window = rootWindow(shell), prefs = shell.dashboard.prefs
        prefs.introduced = true; prefs.toldAboutUsage = true
        await settle()
        await drag(window, y(0), y(3))
        await key(window, 53, "\u{1b}")
        await mouse(window, .leftMouseDragged, y(4))
        await mouse(window, .leftMouseUp, y(4))
        await settle()
        #expect(prefs.order.isEmpty && shell.navigator.screen == .overview)
        // The next drag works again. The rows above and below the tools can't be dragged.
        await drag(window, y(0), y(1))
        await mouse(window, .leftMouseUp, y(1))
        await settle()
        #expect(prefs.order.prefix(2) == [Service.codex.rawValue, Service.claude.rawValue])
        let order = prefs.order
        await drag(window, 798, y(1))
        await mouse(window, .leftMouseUp, y(1))
        await settle()
        #expect(prefs.order == order)
        window.close()
    }

    @Test func longListScrollsWithTheDrag() async {
        let shell = sample(), window = rootWindow(shell), prefs = shell.dashboard.prefs
        prefs.introduced = true; prefs.toldAboutUsage = true
        prefs.byHand = (1...8).map { hand("\($0)", 0.5, resets: 9e6) }
        window.setContentSize(ShellWindows.least)
        await settle()
        // Just under the list, which has room for six rows
        await drag(window, y(0), y(7))
        for step in 0..<20 { await mouse(window, .leftMouseDragged, y(7) + CGFloat(step % 2)) }
        await mouse(window, .leftMouseUp, y(7))
        await settle()
        #expect(prefs.order.count == 14 && prefs.order.firstIndex(of: Service.claude.rawValue)! > 8)
        window.close()
    }

    @Test func optionArrowsMoveTheTool() async {
        let shell = sample(), window = rootWindow(shell), dashboard = shell.dashboard
        dashboard.prefs.introduced = true; dashboard.prefs.toldAboutUsage = true
        window.makeKey()
        await settle()
        let before = dashboard.sidebarTools.map(\.tool), option: NSEvent.ModifierFlags = [.option, .function, .numericPad]
        await key(window, 125, "\u{F701}", option)
        await click(window, 80, y(0))
        await key(window, 126, "\u{F700}", option)
        #expect(dashboard.prefs.order.isEmpty)
        await key(window, 125, "\u{F701}", option)
        #expect(dashboard.sidebarTools.map(\.tool) == [before[1], before[0]] + before[2...])
        #expect(shell.navigator.screen == .tool(before[0]) && dashboard.prefs.sort == .least)
        await arrow(window, down: true)
        #expect(shell.navigator.screen == .tool(before[2]))
        window.close()
    }
}
