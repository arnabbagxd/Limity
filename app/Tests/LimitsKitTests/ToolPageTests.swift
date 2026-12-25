import AppKit
import SwiftUI
import Testing
@testable import LimitsKit

@MainActor @Suite(.serialized) struct ToolPageTests {
    private let now = Dashboard.demoNow
    private var claude: ToolRow { Dashboard.demo().tools.first { $0.service == .claude }! }
    private func window(_ name: String, _ share: Double, _ hours: Double?) -> LimitsKit.Window {
        try! LimitsKit.Window(name, .fraction(share), hours.map { now + $0 * 3600 })
    }
    private func hand(_ period: HandTool.Period = .week, left: Double = 0.4, reset: Double? = 47) -> HandTool {
        HandTool(id: "hand", name: "Perplexity", library: "perplexity", period: period, left: left, setAt: now - 2 * 86400,
                 resetsAt: reset.map { now + $0 * 3600 })
    }

    @Test func answersFirst() {
        let text = ToolPageText(claude, now: now)
        #expect(text.title == "14% left this week")
        #expect(text.line == "May run out Thursday morning, before it resets at " + WallClock().time(claude.long!.resetsAt!))
        #expect(text.warns && text.old == nil && text.action == nil)
    }

    @Test func outlooks() {
        let demo = Dashboard.demo().tools
        let gemini = demo.first { $0.service == .gemini }!, grok = demo.first { $0.service == .grok }!
        #expect(ToolPageText(gemini, now: now).line == "Should last until it resets Friday at \(WallClock().time(gemini.long!.resetsAt!)), with about 30% to spare")
        // The reset is on a later day, so it needs its own day.
        #expect(ToolPageText(grok, now: now).line?.hasPrefix("May run out Friday or Saturday, about 2 days before it resets Monday at ") == true)
        var early = claude
        early.samples = []; early.outlook = .unknown("Not enough use yet to estimate")
        #expect(ToolPageText(early, now: now).line?.hasPrefix("Too early to say if it will last until it resets Thursday at ") == true)
        #expect(ToolPageText.facts(early, extras: nil, now: now).last?.value == "Not enough history yet")
    }

    @Test func usedUp() {
        var row = claude
        row.long = window("Weekly", 0, 26); row.outlook = .usedUp(until: row.long!.resetsAt)
        #expect(ToolPageText(row, now: now).title == "Claude is used up")
        #expect(ToolPageText(row, now: now).line == "Back Thursday at " + WallClock().time(now + 26 * 3600))
        // An empty short limit stops you too, even with most of the week left.
        row = claude
        row.long = window("Weekly", 0.6, 26); row.short = window("5 hours", 0, 2)
        #expect(ToolPageText(row, now: now).title == "Claude is used up")
        #expect(ToolPageText(row, now: now).line == "Back at " + WallClock().time(now + 2 * 3600))
    }

    @Test func signedOut() {
        var row = claude
        row.state = .needsSignIn
        let text = ToolPageText(row, now: now, readAt: now - 3600)
        #expect(text.title == "Signed out of Claude" && text.old == .at(now - 3600) && text.action == .signIn)
        #expect(text.line == "14% was left when last read at \(WallClock().time(now - 3600)). Sign in to update it")
        row.short = nil; row.long = nil
        #expect(ToolPageText(row, now: now).line == "Sign in to see what’s left")
    }

    @Test func withoutAFreshReading() {
        var row = claude
        row.state = .stale(.web, since: now - 3600)
        var text = ToolPageText(row, now: now)
        #expect(!text.warns && text.old == .at(now - 3600) && text.title == "14% left this week")
        #expect(text.line == "Last read \(WallClock().time(now - 3600)). We couldn’t reach the service")
        row.state = .ok
        text = ToolPageText(row, now: now, readAt: now - 3600, online: false)
        #expect(text.old == .at(now - 3600) && text.line == "Offline, last read " + WallClock().time(now - 3600))
        #expect(ToolPageText(row, now: now, readAt: now - 60, online: false).old == nil)
        row.long = window("Weekly", 0.14, -1); row.short = nil
        #expect(ToolPageText(row, now: now).title == "Waiting for a fresh reading")

        var empty = ToolRow(id: "Claude", service: .claude, name: "Claude", state: .checking)
        #expect(ToolPageText(empty, now: now).title == "Checking Claude")
        empty.state = .offline
        #expect(ToolPageText(empty, now: now).title == "You’re offline")
        empty.state = .failed(.timeout)
        #expect(ToolPageText(empty, now: now).action == .retry)
        empty.state = .ok
        #expect(ToolPageText(empty, now: now).title == "No reading yet")
        empty.note = "Uses your Claude limits"
        #expect(ToolPageText(empty, now: now).title == "Uses your Claude limits")
    }

    @Test func chartStopsAtTheLastReading() throws {
        var row = claude
        let fresh = try #require(ToolPageChart(row, text: ToolPageText(row, now: now), now: now))
        #expect(fresh.readAt == nil && fresh.caption == fresh.chart.caption && fresh.chart.estimate(now + 3600) != nil)
        row.state = .needsSignIn
        let old = try #require(ToolPageChart(row, text: ToolPageText(row, now: now, readAt: now - 7200), now: now))
        #expect(old.caption == "No estimate while signed out")
        #expect(old.chart.measured(now - 3600) == nil && old.chart.estimate(now + 3600) == nil)
        row = claude; row.samples = []
        #expect(ToolPageChart(row, text: ToolPageText(row, now: now), now: now) == nil)
    }

    @Test func names() {
        #expect(ToolPageText.limit(window("5 hours", 1, 2)) == "Short limit")
        #expect(ToolPageText.limit(window("Weekly", 1, 2)) == "Weekly limit")
        #expect(ToolPageText.limit(window(LimitsKit.Window.daily, 1, 2)) == "Daily limit")
        #expect(ToolPageText.limit(window("720 hours", 1, 2)) == "Monthly limit")
        #expect(ToolPageText.span("720 hours") == " this month")
        #expect(ToolPageText.span("Included") == "")
        #expect(ToolPageText.heading(window("5 hours", 1, 2)) == "Forecast")
        #expect(ToolPageText.spoken(window("5 hours", 0.5, 1), now: now).hasPrefix("5-hour limit, 50% left, resets "))
    }

    @Test func facts() {
        let list = ToolPageText.facts(claude, extras: nil, now: now)
        #expect(list.map(\.name) == ["Sonnet weekly", "Banked resets", "Estimate based on"])
        #expect(list.map(\.value) == ["91% left", "2, use by Fri 25 Dec", "Your last 6 days"])
        let cost = ToolPageText.facts(claude, extras: nil, cost: Cost(dollars: 38), now: now).last
        #expect(cost == .init(name: "Cost at API prices", value: "About $38 in the last 7 days",
                              detail: "An estimate from Claude Code on this Mac. It’s not part of your bill"))
        var codex = Dashboard.demo().tools.first { $0.service == .codex }!
        codex.samples = []
        #expect(ToolPageText.facts(codex, extras: .codex(credits: .balance(250), grants: []), now: now) == [.init(name: "Credits", value: "250 left")])
        var duet = ToolRow(id: "Claude Duet", service: .duet, name: "Claude Duet")
        duet.long = try! LimitsKit.Window("Credit", .dollars(left: 12, limit: 20), now + 86400)
        #expect(ToolPageText.facts(duet, extras: .duet(end: now + 2 * 86400, grants: []), now: now)
            == [.init(name: "Credit", value: "$12 of $20 left"), .init(name: "Offer ends", value: "Fri 25 Dec")])
    }

    @Test func byHand() {
        #expect(ToolPageText(hand(), now: now).title == "40% left this week")
        #expect(ToolPageText(hand(), now: now).line == "You set this 2 days ago. It changes only when you update it")
        #expect(ToolPageText(hand(.month), now: now).title == "40% left this month")
        let due = ToolPageText(hand(reset: -20), now: now)
        #expect(due.title == "What’s left on Perplexity now?")
        #expect(due.line?.hasSuffix("so the 40% you entered is out of date") == true)
        #expect(ToolPageText.usagePage(hand())?.absoluteString == Library.tool("perplexity")?.usagePage)
        var own = hand(); own.library = nil
        #expect(ToolPageText.usagePage(own) == nil)
    }

    @Test func findsTheTool() {
        let dashboard = Dashboard.demo()
        #expect(ToolPage.row("Claude Duet", dashboard)?.service == .duet)
        #expect(ToolPage.row("gone", dashboard) == nil)
        dashboard.prefs.hidden = ["Claude"]
        #expect(ToolPage.row("Claude", dashboard) == nil)
        let waiting = ToolRow(id: "Antigravity", service: .antigravity, name: "Antigravity", state: .checking)
        let one = Dashboard(store: dashboard.store, prefs: .scratch(), history: dashboard.history, demo: [waiting])
        #expect(ToolPage.row("AntigravityGemini", one)?.id == "Antigravity")
    }

    /// Saves every state when LIMITS_PAGE_SHOTS names a folder.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LIMITS_PAGE_SHOTS"] != nil)) func pictures() async throws {
        let folder = URL(filePath: ProcessInfo.processInfo.environment["LIMITS_PAGE_SHOTS"]!)
        let base = Dashboard.demo(), now = now
        func change(_ edit: (inout ToolRow) -> Void) -> ToolRow { var row = claude; edit(&row); return row }
        func bare(_ state: RowState) -> ToolRow { ToolRow(id: "Claude", service: .claude, name: "Claude", state: state) }
        var rows: [(String, ToolRow)] = [
            ("claude", claude),
            ("usedup", change { $0.long = window("Weekly", 0, 26); $0.outlook = .usedUp(until: now + 26 * 3600)
                $0.samples = $0.samples.map { Sample(at: $0.at, share: max(0, $0.share * 1.3 - 0.3)) } }),
            ("shortempty", change { $0.long = window("Weekly", 0.6, 26); $0.short = window("5 hours", 0, 2); $0.outlook = .lasts(spare: 0.5)
                $0.samples = $0.samples.map { Sample(at: $0.at, share: 0.53 + $0.share * 0.47) } }),
            ("signedout", change { $0.state = .needsSignIn; $0.samples.removeLast(2); $0.outlook = .unknown("Sign in to see an estimate") }),
            ("signedoutbare", bare(.needsSignIn)), ("checking", bare(.checking)), ("offline", bare(.offline)), ("failed", bare(.failed(.timeout))),
            ("stale", change { $0.state = .stale(.web, since: now - 5 * 3600); $0.outlook = .unknown("Waiting for a fresh reading") }),
            ("early", change { $0.samples = []; $0.outlook = .unknown("Not enough use yet to estimate") }),
            ("few", change { $0.long = window("Weekly", 0.88, 142); $0.short = nil; $0.others = []; $0.bank = nil
                $0.samples = (0..<5).map { Sample(at: now - 28800 + Double($0) * 7200, share: 0.92 - Double($0) * 0.01) }
                $0.outlook = .unknown("Not enough use yet to estimate") }),
            ("expired", change { $0.long = window("Weekly", 0.14, -1); $0.short = nil }),
            ("far", change { $0.long = window("Weekly", 0.9, 167.5); $0.samples = []; $0.outlook = .unknown("Not enough use yet to estimate") })
        ]
        for service in [Service.gemini, .grok, .codex] { rows.append((service.short, base.tools.first { $0.service == service }!)) }
        var pages: [(String, ShellModel, String)] = rows.map { name, row in
            (name, ShellModel(Dashboard(store: base.store, prefs: .scratch(), history: base.history, demo: [row])), row.id)
        }
        for (name, tool) in [("hand", hand()), ("handlow", hand(.never, left: 0.1, reset: nil)), ("handdue", hand(reset: -20))] {
            let dashboard = Dashboard.demo(); dashboard.prefs.byHand = [tool]
            pages.append((name, ShellModel(dashboard), tool.id))
        }
        let hidden = Dashboard.demo(); hidden.prefs.hidden = ["Claude"]
        pages += [("hidden", ShellModel(hidden), "Claude"), ("missing", ShellModel(.demo()), "gone")]
        for (name, shell, id) in pages {
            for dark in [true, false] {
                for width in [800, 550] {
                    try await shoot(ToolPage(shell: shell, id: id), width, name == "claude" ? 1040 : 800, dark, folder.appending(path: "\(name)-\(width)-\(dark ? "dark" : "light").png"))
                }
            }
        }
    }

    private func shoot(_ view: some View, _ width: Int, _ height: Int, _ dark: Bool, _ file: URL) async throws {
        let stage = PageStage(view, width: width, height: height, dark: dark)
        try await stage.settle(0.15)
        try PageStage.save(stage.window.contentView!, file)
        stage.close()
    }
}

/// Inside the popover's serialized suite, because clicks and key windows are shared by the whole process.
extension PopoverStage {
@MainActor @Suite(.serialized) struct ToolPageButtonTests {
    /// A live store with a made-up reader, so nothing outside the test is touched.
    @Test func signInAndRefreshButtons() async throws {
        let scratch = FileManager.default.temporaryDirectory.appending(path: "limits2-page-" + UUID().uuidString)
        var checks = 0, asked: Account?
        let store = Store(file: scratch.appending(path: "status.json")) { _, _, _ in checks += 1; throw Failure.login }
        store.included = { $0 == .claude }
        store.onSignIn = { asked = $0 }
        let shell = ShellModel(Dashboard(store: store, prefs: .scratch(), history: History(file: scratch.appending(path: "history.json"))))
        store.connectivity(true)
        await store.jobs[.claude]?.value
        #expect(checks == 1)
        let stage = PageStage(ToolPage(shell: shell, id: "Claude"))
        try await stage.settle()
        try await stage.click(740, 85)
        #expect(asked == .claude)
        try await stage.click(774, 26)
        await store.jobs[.claude]?.value
        #expect(checks == 2)
        stage.close()
    }

    @Test func handButtons() async throws {
        let dashboard = Dashboard.demo(), shell = ShellModel(dashboard)
        dashboard.prefs.byHand = [HandTool(id: "hand", name: "Perplexity", library: "perplexity", period: .week, left: 0.4,
                                           setAt: dashboard.now - 86400, resetsAt: dashboard.now + 86400)]
        let stage = PageStage(ToolPage(shell: shell, id: "hand"))
        try await stage.settle()
        try await stage.click(750, 298)
        #expect(shell.navigator.screen == .addTool("hand"))
        try await stage.click(738, 85)
        let form = stage.window.childWindows?.first
        #expect(form != nil)
        if let view = form?.contentView, let folder = ProcessInfo.processInfo.environment["LIMITS_PAGE_SHOTS"] {
            try PageStage.save(view, URL(filePath: folder).appending(path: "update.png"))
        }
        stage.close()
    }
}
}

/// Stays off the screen, and acts as the key window so SwiftUI accepts the first click.
private final class PageWindow: NSWindow {
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}

private struct PageClickable: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15, *) { content.allowsWindowActivationEvents(true) } else { content }
    }
}

@MainActor private final class PageStage {
    let window: NSWindow
    private let height: CGFloat

    init(_ view: some View, width: Int = 800, height: Int = 480, dark: Bool = true) {
        _ = NSApplication.shared
        self.height = CGFloat(height)
        let frame = NSRect(x: -9000, y: -9000, width: width, height: height)
        window = PageWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false; window.alphaValue = 0
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let host = NSHostingView(rootView: view.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Theme.window).modifier(PageClickable()))
        host.sizingOptions = []
        window.contentView = host
        window.setFrame(frame, display: true)
        window.orderFrontRegardless()
    }

    func settle(_ seconds: Double = 0.5) async throws {
        window.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(seconds))
    }

    /// Points count from the top left.
    func click(_ x: CGFloat, _ y: CGFloat) async throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            NSApp.sendEvent(NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: height - y), modifierFlags: [],
                                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                               context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!)
            try await settle(0.05)
        }
        try await settle()
    }

    func close() {
        window.childWindows?.forEach { $0.close() }
        window.close()
    }

    static func save(_ view: NSView, _ file: URL) throws {
        let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        try image.representation(using: .png, properties: [:])?.write(to: file)
    }
}
