import AppKit
import SwiftUI
import Testing
import UserNotifications
@testable import LimitsKit

private typealias Window = LimitsKit.Window
/// Dashboard.demoNow
private let now = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 10, minute: 40))!
private let hour = 3600.0
private func window(_ name: String, _ share: Double, _ hours: Double?) -> Window { try! Window(name, .fraction(share), hours.map { now + $0 * hour }) }
private func week(_ service: Service, _ share: Double, _ outlook: Outlook = .lasts(spare: 0.2)) -> ToolRow {
    var row = ToolRow(id: service.rawValue, service: service, name: service.short)
    row.long = window("Weekly", share, 100); row.outlook = outlook
    return row
}
private func runsOut(_ from: Double, _ to: Double, reset: Double = 100) -> Outlook { .runsOut(now + from * hour ... now + to * hour, reset: now + reset * hour) }
@MainActor private func fresh() -> Alerts { Alerts(MemoryDefaults(suiteName: "limits2.none")!) }
private func reading(_ shares: [String: Double]) -> Reading { try! Reading(shares.map { window($0.key, $0.value, 50) }, at: now) }

// MARK: How often tools are checked

@Test @MainActor func fastDropsAreNoticed() {
    #expect(Pace.dropped(from: reading(["Weekly": 0.6]), to: reading(["Weekly": 0.55])))
    #expect(!Pace.dropped(from: reading(["Weekly": 0.6]), to: reading(["Weekly": 0.56])))
    #expect(!Pace.dropped(from: reading(["Weekly": 0.1]), to: reading(["Weekly": 1])))
    #expect(!Pace.dropped(from: reading(["5 hours": 0.9]), to: reading(["Weekly": 0.1])))
}

@Test @MainActor func lowToolsAreCheckedMoreOften() {
    func pause(_ row: ToolRow, saving: Bool = false, open: Bool = false) -> TimeInterval {
        let base = Dashboard.demo()
        return Dashboard(store: base.store, prefs: .scratch(), history: base.history, demo: [row]).pause(row.account, saving: saving, open: open)
    }
    #expect(pause(week(.claude, 0.31)) == 600 && pause(week(.claude, 0.3)) == 180)
    // A whole web page each time
    #expect(pause(week(.gemini, 0.1)) == 300)
    // Used up, saving power, or a failed check
    #expect(pause(week(.claude, 0)) == 600 && pause(week(.claude, 0.1), saving: true) == 600)
    var stale = week(.claude, 0.1)
    stale.state = .stale(.web, since: now)
    #expect(pause(stale) == 600 && pause(stale, open: true) == 600)
    // While someone is looking
    #expect(pause(week(.claude, 0.9), open: true) == 60 && pause(week(.gemini, 0.9), open: true) == 120)
    #expect(pause(week(.claude, 0), open: true) == 600 && pause(week(.claude, 0.9), saving: true, open: true) == 600)
}

@MainActor private final class Counter { var checks: [Account] = []; var share = 0.6 }

@Test @MainActor func onlyBusyToolsAreCheckedBetween() async {
    let counter = Counter(), file = FileManager.default.temporaryDirectory.appending(path: "pace-\(UUID().uuidString).json")
    defer { try? FileManager.default.removeItem(at: file) }
    let store = Store(file: file) { service, _, _ in
        counter.checks.append(service)
        return WebResult(reading: reading(["Weekly": counter.share]))
    }
    store.included = { $0 == .claude || $0 == .codex }
    store.connectivity(true)
    for job in store.jobs.values { await job.value }
    #expect(counter.checks.count == 2 && store.dropping.isEmpty)
    let pause: (Account) -> TimeInterval = { $0 == .claude ? 180 : 600 }
    store.refreshBusy(at: Date() + 120, pause: pause)
    #expect(store.jobs.isEmpty)
    counter.share = 0.5
    store.refreshBusy(at: Date() + 175, pause: pause)
    #expect(Set(store.jobs.keys) == [.claude])
    for job in store.jobs.values { await job.value }
    #expect(store.dropping == [.claude])
    // The next reading is steady again
    store.refreshBusy(at: Date() + 400, pause: pause)
    for job in store.jobs.values { await job.value }
    #expect(store.dropping.isEmpty)
    store.locked = true
    store.refreshBusy(at: Date() + 9000, pause: pause)
    #expect(store.jobs.isEmpty)
}

// MARK: Rules

@Test @MainActor func earlyAlertNeedsTwoReadings() {
    let alerts = fresh()
    func review(_ row: ToolRow, _ minutes: Double, _ choices: Alerts.Choices = .all) -> [AlertEvent] {
        var row = row
        row.readAt = now + minutes * 60
        return alerts.review([row], choices, now: now, clock: WallClock(twentyFour: false))
    }
    let early = week(.grok, 0.59, runsOut(45, 60))
    #expect(review(early, 0).isEmpty)
    // Another tool answered, so the same reading is looked at again
    #expect(review(early, 0).isEmpty)
    // In between it looked fine, so counting starts again
    #expect(review(week(.grok, 0.59), 10).isEmpty && review(early, 20).isEmpty)
    let events = review(early, 30)
    #expect(events.map(\.kind) == [.early] && events.first?.title == "Grok Bot may run out early")
    #expect(events.first?.text == "It may run out on Friday, about 2 days before it resets")
    #expect(review(early, 40).isEmpty)
    // Running low later still has its own alert
    #expect(review(week(.grok, 0.2, runsOut(45, 60)), 50).map(\.kind) == [.low])
}

@Test @MainActor func noEarlyAlertWithoutAReason() {
    func kinds(_ row: ToolRow, _ choices: Alerts.Choices = .all) -> [AlertEvent.Kind] {
        let alerts = fresh()
        return [0.0, 10, 20].flatMap { minutes -> [AlertEvent] in
            var row = row
            row.readAt = now + minutes * 60
            return alerts.review([row], choices, now: now)
        }.map(\.kind)
    }
    #expect(kinds(week(.claude, 0.5, runsOut(80, 84))) == [.early])
    // Less than 12 hours before the reset, not sure enough, already low, or turned off
    #expect(kinds(week(.claude, 0.5, runsOut(90, 94))).isEmpty)
    #expect(kinds(week(.claude, 0.5, .unknown("Could go either way"))).isEmpty)
    #expect(kinds(week(.claude, 0.15, runsOut(20, 24))) == [.low])
    #expect(kinds(week(.claude, 0.5, runsOut(20, 24)), Alerts.Choices(low: true)).isEmpty)
}

@Test @MainActor func oneModelsLimit() {
    let alerts = fresh(), clock = WallClock(twentyFour: false)
    func review(_ share: Double, main: Double = 0.5, _ choices: Alerts.Choices = .all) -> [AlertEvent] {
        var row = week(.claude, main)
        row.others = [window("Sonnet only", share, 100)]
        return alerts.review([row], choices, now: now, clock: clock)
    }
    #expect(review(0.6).isEmpty && review(0.12, Alerts.Choices(low: true)).isEmpty)
    let low = review(0.12)
    #expect(low.map(\.title) == ["Sonnet has 12% left this week"] && low[0].tool == "Claude")
    #expect(low[0].text.hasSuffix(". Other Claude models still work"))
    #expect(review(0.1).isEmpty)
    #expect(review(0).map(\.title) == ["Sonnet is used up"] && review(0).isEmpty)
    // The menu bar follows the tool, not the model
    var row = week(.claude, 0.5)
    row.others = [window("Sonnet only", 0, 100)]
    #expect(row.left(now) == 0.5)
    #expect(!AlertEvent.model(week(.claude, 0), window("Sonnet only", 0, 100), works: false, now, clock).text.contains("Other"))
    // Only Claude has limits for one model
    var antigravity = week(.antigravity, 0.5)
    antigravity.others = [window("Something", 0.1, 100)]
    #expect(antigravity.models.isEmpty)
}

@Test @MainActor func chosenLevel() {
    let alerts = fresh()
    func review(_ share: Double, _ level: Double) -> [AlertEvent.Kind] {
        var choices = Alerts.Choices.all
        choices.level = level
        return alerts.review([week(.claude, share)], choices, now: now).map(\.kind)
    }
    #expect(review(0.51, 0.5).isEmpty && review(0.45, 0.5) == [.low] && review(0.4, 0.5).isEmpty)
    // Lowered: the new level gets its own alert, once
    #expect(review(0.4, 0.2).isEmpty && review(0.2, 0.2) == [.low] && review(0.15, 0.2).isEmpty)
    // Raised: nothing that was already below it
    #expect(review(0.15, 0.5).isEmpty)
    #expect(review(0, 0.5) == [.out] && review(0, 0.1).isEmpty)
    // Orange still means 20%
    #expect(!window("Weekly", 0.45, 100).low)
}

@Test @MainActor func olderAlertsAreRemembered() throws {
    // Saved by a version that always used 20%
    let defaults = MemoryDefaults(suiteName: "limits2.none")!
    let reset = (now + 100 * hour).timeIntervalSinceReferenceDate
    defaults.set(Data(#"{"marks":{"Claude|Weekly":{"reset":\#(reset),"low":true,"out":false,"back":false,"empty":false}},"working":["Claude"]}"#.utf8), forKey: "alerts")
    #expect(Alerts(defaults).review([week(.claude, 0.15)], .all, now: now).isEmpty)
    var ten = Alerts.Choices.all
    ten.level = 0.1
    #expect(Alerts(defaults).review([week(.claude, 0.09)], ten, now: now).map(\.kind) == [.low])
}

@Test @MainActor func suggestsOnlyGoodTools() {
    let low = week(.claude, 0.1), muse = week(.muse, 0.88), gemini = week(.gemini, 0.5)
    func best(_ rows: [ToolRow]) -> String? { Suggestion.best(rows, besides: "Claude", now: now)?.text }
    #expect(best([low, gemini, muse]) == "Muse has the most left, 88%")
    #expect(best([low, gemini]) == "Gemini has 50% left")
    var old = muse; old.state = .stale(.web, since: now)
    #expect(best([low, old, gemini]) == "Gemini has 50% left")
    #expect(best([low, week(.muse, 0.88, runsOut(5, 9)), gemini]) == "Gemini has 50% left")
    #expect(best([low, week(.gemini, 0.2)]) == nil && best([low]) == nil)

    let demo = Dashboard.demo()
    #expect(demo.suggestion?.row.service == .muse)
    demo.prefs.hidden = ["Muse"]
    #expect(demo.suggestion?.row.service != .muse)
    demo.prefs.hidden = ["Claude"]
    #expect(demo.suggestion == nil)
}

// MARK: Mac notifications

@MainActor private final class FakeCenter: NoticeCenter {
    var now = UNAuthorizationStatus.notDetermined, answer = UNAuthorizationStatus.authorized
    var asked = 0, sent: [Notice] = [], refuses = false
    /// Keeps the question open until `reply` is called
    var waits = false
    private var question: CheckedContinuation<Void, Never>?
    func reply() { question?.resume(); question = nil }
    func status() async -> UNAuthorizationStatus { now }
    func request() async throws -> Bool {
        asked += 1
        if waits { await withCheckedContinuation { question = $0 } }
        if refuses { throw UNError(.notificationsNotAllowed) }
        now = answer
        if answer == .denied { throw UNError(.notificationsNotAllowed) }
        return true
    }
    func add(_ notice: Notice) async throws { sent.append(notice) }
}

@Test @MainActor func notificationsNeedAYes() async {
    let center = FakeCenter(), notices = Notices(center), dashboard = Dashboard.demo(), events = dashboard.sampleAlerts()
    var own = 0
    notices.fallback = { own += $0.count }
    func show(_ events: [AlertEvent]) async { await notices.show(events) { dashboard.screen(for: $0) } }
    // Never asks by itself
    await show(events)
    #expect(notices.access == .notAsked && center.asked == 0 && center.sent.isEmpty && own == 0)
    await notices.ask()
    #expect(notices.access == .allowed)
    await show([events[0]])
    #expect(center.sent == [Notice(id: "Claude|low", title: "Claude has 14% left this week",
                                   text: "It may run out Thursday morning. Muse has the most left, 88%", target: "Claude", instead: .muse)])
    center.sent = []
    await show(events)
    #expect(center.sent.count == 3 && center.sent[2].title == "3 more changes" && center.sent[2].target.isEmpty && center.sent[2].instead == nil)
    // Turned off in System Settings since
    center.now = .denied; center.sent = []
    await show(events)
    #expect(notices.access == .denied && center.sent.isEmpty && own == 0)
}

@Test @MainActor func aNoIsRespected() async {
    let center = FakeCenter(), notices = Notices(center)
    center.answer = .denied
    var own = 0
    notices.fallback = { own += $0.count }
    await notices.ask()
    await notices.show(Dashboard.demo().sampleAlerts()) { _ in .overview }
    #expect(notices.access == .denied && own == 0 && center.sent.isEmpty)
}

@Test @MainActor func ownAlertsOnlyWhenMacOSRefuses() async {
    let center = FakeCenter(), notices = Notices(center)
    center.refuses = true
    var own = 0
    notices.fallback = { own += $0.count }
    await notices.ask()
    await notices.show(Dashboard.demo().sampleAlerts()) { _ in .overview }
    #expect(notices.access == .unavailable && own == 5)
    #expect(Notices().access == .unavailable)
    let home = URL(filePath: "/Users/me")
    func installed(_ path: String) -> Bool { Notices.installed(URL(filePath: path), home: home) }
    #expect(installed("/Applications/Limity.app") && installed("/Users/me/Applications/Limity.app"))
    #expect(!installed("/Volumes/Limity/Limity.app") && !installed("/private/var/folders/x/AppTranslocation/y/d/Limity.app"))
}

@Test @MainActor func offerWaitsForItsTurn() async {
    let notices = Notices(FakeCenter()), dashboard = Dashboard.demo()
    #expect(AlertOffer.step(notices, dashboard) == nil)
    await notices.read()
    #expect(AlertOffer.step(notices, dashboard) == nil)
    dashboard.prefs.introduced = true
    #expect(AlertOffer.step(notices, dashboard) == .ask)
    dashboard.prefs.alerts = false
    #expect(AlertOffer.step(notices, dashboard) == nil)
    dashboard.prefs.alerts = true
    let base = Dashboard.demo(), empty = Dashboard(store: base.store, prefs: .scratch(), history: base.history, demo: [])
    empty.prefs.introduced = true
    #expect(AlertOffer.step(notices, empty) == nil)
    dashboard.prefs.alertsOffered = true
    #expect(AlertOffer.step(notices, dashboard) == nil)
}

/// Waits for the question, answers it, and returns once the answer is known.
@MainActor private func answer(_ center: FakeCenter, _ notices: Notices, _ meanwhile: () async -> Void) async {
    center.waits = true
    let ask = Task { await notices.ask() }
    while center.asked == 0 { await Task.yield() }
    await meanwhile()
    center.reply()
    await ask.value
}

@Test @MainActor func offerHelpsAfterANo() async {
    let center = FakeCenter(), notices = Notices(center), dashboard = Dashboard.demo()
    dashboard.prefs.introduced = true
    center.answer = .denied
    await notices.read()
    await answer(center, notices) {
        #expect(AlertOffer.step(notices, dashboard) == .asking)
        // Looking at another app and back, or a second click, changes nothing.
        await notices.read(); await notices.ask()
        #expect(AlertOffer.step(notices, dashboard) == .asking && center.asked == 1)
    }
    AlertOffer.settle(notices, dashboard.prefs)
    #expect(AlertOffer.step(notices, dashboard) == .off && !dashboard.prefs.alertsOffered)
    // Allowed in System Settings, then turned off there: that was a choice.
    center.now = .authorized
    await notices.read(); AlertOffer.settle(notices, dashboard.prefs)
    #expect(AlertOffer.step(notices, dashboard) == nil)
    center.now = .denied
    await notices.read()
    #expect(AlertOffer.step(notices, dashboard) == nil)
}

@Test @MainActor func offerGoesAfterAYesOrARefusal() async {
    for refuses in [false, true] {
        let center = FakeCenter(), notices = Notices(center), dashboard = Dashboard.demo()
        dashboard.prefs.introduced = true
        center.refuses = refuses
        await notices.read()
        await answer(center, notices) {}
        AlertOffer.settle(notices, dashboard.prefs)
        #expect(AlertOffer.step(notices, dashboard) == nil && !notices.asking && dashboard.prefs.alertsOffered == !refuses)
    }
}

@Test @MainActor func alertCommandBracketGoesBack() async throws {
    _ = NSApplication.shared
    let shell = ShellModel(Dashboard.demo(prefs: Prefs(ForgetfulDefaults.make())))
    shell.navigator.go(.addTool(nil))
    let window = ShellWindows(shell).make()
    window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
    window.layoutIfNeeded()
    try await Task.sleep(for: .milliseconds(200))
    func press(_ flags: NSEvent.ModifierFlags) throws -> Bool {
        window.performKeyEquivalent(with: try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
            windowNumber: window.windowNumber, context: nil, characters: "[", charactersIgnoringModifiers: "[", isARepeat: false, keyCode: 33)))
    }
    #expect(try !press([]) && shell.navigator.screen == .addTool(nil))
    #expect(try press(.command) && shell.navigator.screen != .addTool(nil))
}

@Test @MainActor func alertChoicesAreSaved() {
    let defaults = MemoryDefaults(suiteName: "limits2.none")!, prefs = Prefs(defaults)
    #expect(prefs.alerts && prefs.alertEarly && prefs.alertModel && prefs.alertLevel == 0.2 && !prefs.alertsOffered && prefs.shortcut == nil)
    prefs.alerts = false; prefs.alertLevel = 0.5; prefs.alertEarly = false; prefs.alertModel = false
    prefs.shortcut = Shortcut(key: 37, flags: [.option, .command], characters: "l")
    let next = Prefs(defaults)
    #expect(!next.alerts && !next.alertEarly && !next.alertModel && next.alertLevel == 0.5 && next.shortcut?.text == "⌥⌘L")
    prefs.shortcut = nil
    #expect(Prefs(defaults).shortcut == nil)
    defaults.set(0.33, forKey: "alertLevel")
    #expect(Prefs(defaults).alertLevel == 0.2)
}

// MARK: Shortcut

@Test func shortcutNeedsAModifier() {
    #expect(Shortcut(key: 37, flags: [], characters: "l") == nil && Shortcut(key: 37, flags: .shift, characters: "L") == nil)
    let all = Shortcut(key: 49, flags: [.command, .shift, .option, .control, .capsLock], characters: " ")
    #expect(all?.text == "⌃⌥⇧⌘Space" && all?.spoken == "Control Option Shift Command Space")
}

/// Set ALERT_RENDERS to a folder to save pictures of the new states.
@Test(.enabled(if: ProcessInfo.processInfo.environment["ALERT_RENDERS"] != nil)) @MainActor func alertRenders() async throws {
    let folder = URL(filePath: ProcessInfo.processInfo.environment["ALERT_RENDERS"]!)
    _ = NSApplication.shared
    for dark in [true, false] {
        for (name, status, screen) in [("offer", UNAuthorizationStatus.notDetermined, Screen.overview), ("allowed", .authorized, .settings),
                                       ("ask", .notDetermined, .settings), ("denied", .denied, .settings), ("off", .authorized, .settings),
                                       ("asking", .notDetermined, .overview), ("no", .denied, .overview), ("back", .authorized, .addTool(nil))] {
            let center = FakeCenter()
            center.now = status
            let dashboard = Dashboard.demo(prefs: Prefs(ForgetfulDefaults.make())), shell = ShellModel(dashboard, notices: Notices(center))
            dashboard.prefs.introduced = true
            dashboard.prefs.alerts = name != "off"
            if name == "allowed" { dashboard.prefs.shortcut = Shortcut(key: 37, flags: [.option, .command], characters: "l") }
            await shell.notices.read()
            var question: Task<Void, Never>?
            if name == "asking" {
                center.waits = true
                question = Task { await shell.notices.ask() }
            }
            defer { center.reply(); question?.cancel() }
            shell.navigator.go(screen)
            let window = ShellWindows(shell).make()
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.setContentSize(NSSize(width: 1008, height: name == "allowed" ? 1300 : 900))
            window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(200))
            let view = try #require(window.contentView?.superview), rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: rep)
            try #require(rep.representation(using: .png, properties: [:])).write(to: folder.appending(path: name + (dark ? "-dark.png" : "-light.png")))
        }
    }
}

@Test @MainActor func shortcutIsRegisteredWithMacOS() throws {
    let rare = try #require(Shortcut(key: 111, flags: [.control, .option, .shift, .command], characters: "")), key = HotKey()
    #expect(rare.name == "F12" && !rare.takenByMac)
    #expect(key.use(rare))
    // Nobody else can take it now, and it is free again afterwards.
    let other = HotKey()
    #expect(!other.use(rare))
    #expect(key.use(nil) && other.use(rare) && other.use(nil))
    if let space = Shortcut(key: 49, flags: .command, characters: " ") { print("⌘Space taken by macOS:", space.takenByMac) }
}
