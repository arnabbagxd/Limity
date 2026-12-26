import AppKit
import SwiftUI
import Testing
@testable import LimitsKit

@Suite struct WindowReorderTests {
    let ids = ["a", "b", "c", "d"]
    var drag: WindowReorder { WindowReorder("b", ids: ids, heights: ["a": 72, "b": 72, "c": 72, "d": 72])! }

    @Test func staysUntilHalfway() {
        #expect(drag.dragged(by: 36).target == 1)
        #expect(drag.dragged(by: 37).target == 2)
        #expect(drag.dragged(by: -37).target == 0)
        #expect(drag.dragged(by: 109).target == 3)
    }

    @Test func staysInsideTheList() {
        #expect(drag.dragged(by: 5000).translation == 144)
        #expect(drag.dragged(by: -5000).translation == -72)
        #expect(drag.dragged(by: -5000).target == 0)
    }

    @Test func othersOpenAGap() {
        let down = drag.dragged(by: 80)
        #expect(ids.map(down.offset(of:)) == [0, 80, -72, 0])
        #expect(down.remaining == 8)
        let up = drag.dragged(by: -60)
        #expect(ids.map(up.offset(of:)) == [72, -60, 0, 0])
        #expect(up.remaining == 12)
        #expect(drag.dragged(by: 10).remaining == 10)
    }

    @Test func tallRows() {
        let drag = WindowReorder("a", ids: ["a", "b", "c"], heights: ["a": 72, "b": 240, "c": 72])!
        #expect(drag.dragged(by: 119).target == 0)
        #expect(drag.dragged(by: 121).target == 1)
        #expect(drag.dragged(by: 300).target == 2)
        #expect(drag.dragged(by: 300).remaining == -12)
    }

    @Test func needsEveryHeight() {
        #expect(WindowReorder("x", ids: ids, heights: [:]) == nil)
        #expect(WindowReorder("a", ids: ids, heights: ["a": 1]) == nil)
    }
}

@MainActor @Suite struct WindowContentTests {
    private func claude() -> (ToolRow, Date) {
        let dashboard = Dashboard.demo()
        return (dashboard.tools.first { $0.service == .claude }!, dashboard.now)
    }

    @Test func chartFollowsTheLimit() throws {
        let (row, now) = claude()
        let chart = try #require(WindowChart(row, now: now))
        #expect(abs(chart.length - 7 * 86400) < 1)
        #expect(chart.measured(now + 60) == nil)
        #expect(chart.estimate(now - 60) == nil)
        #expect(chart.estimate(chart.end)! < 0.001)
        #expect(chart.ticks(spacing: 40000).first?.text.hasPrefix("Fri") == true)
        #expect(chart.caption == Words.likelyEmpty(chart.now + 18.0 * 3600 + 1200 ... chart.now + 25.0 * 3600 + 1200, now: now))
    }

    @Test func noChartWithoutSamples() {
        var (row, now) = claude()
        row.samples = Array(row.samples.suffix(2))
        #expect(WindowChart(row, now: now) == nil)
        // Samples from before the last reset say nothing about this period.
        row.samples = (0..<9).map { Sample(at: now - 30 * 86400 + Double($0) * 3600, share: 0.5) }
        #expect(WindowChart(row, now: now) == nil)
    }

    @Test func staleReadingsStopWhereTheyStopped() throws {
        var (row, now) = claude()
        row.state = .stale(.web, since: now - 7200)
        let chart = try #require(WindowChart(row, now: now))
        #expect(chart.measured(now - 3600) == nil)
        #expect(chart.measured(now - 7300) != nil)
    }

    @Test func notes() {
        var (row, now) = claude()
        #expect(WindowNote(row, filter: .all, now: now).warns)
        #expect(WindowNote(row, filter: .hourly, now: now).detail == "Weekly limit is low, 14% left")
        row.state = .stale(.web, since: Calendar.current.date(bySettingHour: 9, minute: 10, second: 0, of: now)!)
        #expect(WindowNote(row, filter: .all, now: now).title == "Couldn’t reach Claude")
        #expect(WindowNote(row, filter: .all, now: now).detail?.hasPrefix("Last read ") == true)
        #expect(WindowNote(row, filter: .all, now: now, online: false).title == "Offline")
        row.state = .needsSignIn
        #expect(WindowNote(row, filter: .all, now: now).action == .signIn)
        #expect(WindowNote(row, filter: .all, now: now).title == "Sign-in expired")
        let columns = WindowColumns(width: 800, compact: false, filter: .all)
        #expect(!WindowRow.sentence(row, columns: columns, now: now).contains("%"))
        row.short = nil; row.long = nil
        #expect(WindowNote(row, filter: .all, now: now).title == "Not signed in")
        row.state = .failed(.web)
        #expect(WindowNote(row, filter: .all, now: now).title == "Couldn’t reach Claude")
        #expect(WindowNote(row, filter: .all, now: now).detail == "Trying again within 10 min")
        // Nothing is tried without a connection, so there is no button either.
        #expect(WindowNote(row, filter: .all, now: now, online: false).title == "Offline")
        #expect(WindowNote(row, filter: .all, now: now, online: false).action == nil)
        row.state = .failed(.timeout)
        #expect(WindowNote(row, filter: .all, now: now).action == .retry)
        #expect(WindowNote(row, filter: .all, now: now).title == "The check took too long")
    }

    @Test func smallestWindowKeepsTheOutlook() {
        let small = WindowColumns(width: 551, compact: true, filter: .all)
        #expect(551 - 48 - small.tool - small.short - small.long == 183)
        #expect(small.height == 40)
    }

    @Test func dailyNote() {
        let dashboard = Dashboard.demo()
        let duet = dashboard.tools.first { $0.service == .duet }!
        #expect(WindowNote(duet, filter: .daily, now: dashboard.now).detail == "Resets midnight")
        #expect(WindowNote(duet, filter: .all, now: dashboard.now).detail == "About 70% to spare")
    }

    @Test func toolbarMakesRoom() {
        #expect(WindowToolbarLayout.filterX(width: 799, title: 69, filter: 259, actions: 123, column: 200) == 200)
        #expect(WindowToolbarLayout.filterX(width: 551, title: 69, filter: 259, actions: 149, column: 168) == 119)
        #expect(WindowToolbarLayout.filterX(width: 500, title: 69, filter: 259, actions: 149, column: 168) == 105)
    }

    @Test func words() {
        let christmas = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 9))!
        #expect(WindowWords.day(christmas) == "Fri 25 Dec")
        #expect(WindowWords.weekday(christmas) == "Fri")
        #expect(WindowWords.missing(.hourly, ["A", "B", "C"]) == "A, B and C have no hourly limit")
        #expect(WindowWords.missing(.daily, ["A"]) == "A has no daily limit")
        #expect(WindowWords.missing(.daily, ["A", "B", "C", "D", "E"], others: true) == "The other 5 tools have no daily limit")
        #expect(WindowWords.missing(.daily, ["A", "B", "C", "D"]) == "4 tools have no daily limit")
        #expect(WindowWords.outdated(0) == nil && WindowWords.outdated(1) == "1 tool not up to date" && WindowWords.outdated(4) == "4 tools not up to date")
        #expect(WindowWords.sorted(.least) == "Sorted by least left")
    }
}

/// Stays off the screen, and acts as the key window so SwiftUI accepts the first click.
final class HiddenWindow: NSWindow {
    override func constrainFrameRect(_ frame: NSRect, to screen: NSScreen?) -> NSRect { frame }
    override var isKeyWindow: Bool { true }
    override var canBecomeKey: Bool { true }
}
/// The test app is never active, and SwiftUI otherwise ignores the click that would activate a window.
struct Clickable: ViewModifier {
    func body(content: Content) -> some View {
        if #available(macOS 15, *) { content.allowsWindowActivationEvents(true) } else { content }
    }
}

/// Drives the real view in an offscreen window.
@MainActor private final class Stage {
    let window: NSWindow
    private let size: CGSize

    init(_ dashboard: Dashboard, width: CGFloat = 800, height: CGFloat = 816, dark: Bool = true, introduced: Bool = true, told: Bool = true, onSignIn: ((Account) -> Void)? = nil) {
        _ = NSApplication.shared
        dashboard.prefs.introduced = introduced; dashboard.prefs.toldAboutUsage = told
        size = CGSize(width: width, height: height)
        window = HiddenWindow(contentRect: CGRect(origin: CGPoint(x: -9000, y: -9000), size: size),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true; window.titleVisibility = .hidden; window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = NSHostingView(rootView: MainWindow(dashboard: dashboard, onSignIn: onSignIn).modifier(Clickable()))
        window.setContentSize(size)
        window.alphaValue = 0
        window.setFrameOrigin(CGPoint(x: -9000, y: -9000))
        window.orderFrontRegardless()
    }

    func settle(_ seconds: Double = 0.5) async {
        window.contentView?.layoutSubtreeIfNeeded()
        try? await Task.sleep(for: .seconds(seconds))
    }

    /// Points count from the top left, as in Figma.
    func mouse(_ type: NSEvent.EventType, _ x: CGFloat, _ y: CGFloat) async {
        let event = NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: size.height - y), modifierFlags: [],
                                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                       context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
        NSApp.sendEvent(event)
        await settle(0.05)
    }

    func click(_ x: CGFloat, _ y: CGFloat) async {
        await mouse(.leftMouseDown, x, y); await mouse(.leftMouseUp, x, y); await settle()
    }

    func key(_ code: UInt16, _ text: String, _ flags: NSEvent.ModifierFlags = []) async {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            NSApp.sendEvent(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                             windowNumber: window.windowNumber, context: nil, characters: text,
                                             charactersIgnoringModifiers: text, isARepeat: false, keyCode: code)!)
        }
        await settle(0.4)
    }

    /// Saves a picture when LIMITS_WINDOW_SHOTS names a folder.
    func shoot(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["LIMITS_WINDOW_SHOTS"], let view = window.contentView?.superview,
              let image = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: name + ".png"))
    }
}

/// Inside the popover's serialized suite, because the Escape key one test presses reaches a drag in any window of the process.
extension PopoverStage {
@MainActor @Suite(.serialized) struct WindowStageTests {
    private func extra(_ name: String, _ short: Double, _ long: Double, _ now: Date) -> ToolRow {
        ToolRow(id: "Antigravity" + name, service: .antigravity, name: "Antigravity, " + name,
                short: try! Window("5 hours", .fraction(short), now + 9000), long: try! Window("Weekly", .fraction(long), now + 400_000),
                outlook: .lasts(spare: 0.5))
    }
    private func custom(_ rows: [ToolRow]) -> Dashboard {
        let base = Dashboard.demo()
        return Dashboard(store: base.store, prefs: .scratch(), history: base.history, demo: rows)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["LIMITS_WINDOW_SHOTS"] != nil)) func pictures() async {
        for dark in [true, false] {
            let look = dark ? "dark" : "light"
            func shot(_ name: String, _ dashboard: Dashboard, width: CGFloat = 800, height: CGFloat = 816) async {
                let stage = Stage(dashboard, width: width, height: height, dark: dark)
                await stage.settle(); stage.shoot(name + "-" + look); stage.window.close()
            }
            let open = Dashboard.demo(); open.open = "Claude"
            await shot("open", open, height: 821)
            await shot("open640", open, width: 640, height: 860)
            let lasting = Dashboard.demo(); lasting.open = "Gemini"
            await shot("lasting", lasting, height: 821)
            await shot("all", .demo())
            let first = Stage(.demo(), dark: dark, introduced: false)
            await first.settle(); first.shoot("first-" + look); first.window.close()
            for width in [800.0, 551] {
                let usage = Stage(.demo(), width: width, dark: dark, told: false)
                await usage.settle(); usage.shoot("usage-\(Int(width))-" + look); usage.window.close()
            }
            await shot("smallest", .demo(), width: 551, height: 560)
            await shot("smallest-tall", .demo(), width: 551, height: 660)
            for filter in [LimitFilter.hourly, .daily, .weekly] {
                let dashboard = Dashboard.demo(); dashboard.filter = filter
                await shot(filter.rawValue.lowercased(), dashboard)
            }
            let hourlyOpen = Dashboard.demo(); hourlyOpen.filter = .hourly; hourlyOpen.open = "Claude"
            await shot("hourly-open", hourlyOpen)
            let now = Dashboard.demoNow, tools = Dashboard.demo().tools
            let many = custom(tools + [extra("Gemini", 0.92, 0.9, now), extra("Claude", 1, 0.96, now), extra("A very long pool name indeed", 0.4, 0.5, now)])
            await shot("compact", many, height: 579)
            await shot("compact640", many, width: 640, height: 420)
            var bad = tools
            bad[0].state = .stale(.web, since: now - 5400)
            bad[1].state = .needsSignIn; bad[1].short = nil; bad[1].long = nil
            bad[2].state = .failed(.web); bad[2].long = nil
            bad[3].state = .unavailable("Not in your plan"); bad[3].long = nil; bad[3].short = nil
            bad[4].state = .checking; bad[4].long = nil; bad[4].short = nil
            bad[5].state = .notInstalled; bad[5].long = nil
            bad.append(extra("A very long pool name indeed", 0.4, 0.5, now))
            bad.append(ToolRow(id: "x", service: .muse, name: "Muse", state: .offline))
            await shot("problems", custom(bad), height: 1000)
            await shot("problems551", custom(bad), width: 551, height: 740)
            await shot("problems640", custom(bad), width: 640, height: 800)
            let none = custom([tools[2]]); none.filter = .daily
            await shot("nolimit", none, height: 460)
            await shot("notools", custom([]), height: 460)
            var few = tools[0]; few.samples = []; few.outlook = .unknown("Not enough use yet to estimate")
            let fewer = custom([few] + tools.dropFirst()); fewer.open = "Claude"
            await shot("few", fewer, height: 760)
        }
    }

    @Test func clickOpensAndCloses() async {
        let dashboard = Dashboard.demo(), stage = Stage(dashboard)
        await stage.settle()
        await stage.click(300, 366)
        #expect(dashboard.open == "Claude")
        await stage.click(300, 366)
        #expect(dashboard.open == nil)
        stage.window.close()
    }

    @Test func handToolDragsWithTheOthers() async {
        let dashboard = Dashboard.demo()
        dashboard.prefs.byHand = [HandTool(id: "hand", name: "Suno", library: "suno", period: .month, left: 0.8, setAt: dashboard.now,
                                           resetsAt: dashboard.now + 86400)]
        let stage = Stage(dashboard)
        await stage.settle()
        let before = dashboard.rows.map(\.id), y = 366.0 + 6 * 72
        await stage.mouse(.leftMouseDown, 300, y)
        for step in 1...10 { await stage.mouse(.leftMouseDragged, 340, y - 15 * Double(step)) }
        await stage.settle(); stage.shoot("dragging-hand")
        await stage.mouse(.leftMouseUp, 340, y - 150)
        await stage.settle()
        #expect(dashboard.items.map(\.id) == before[..<4] + ["hand"] + before[4...] && dashboard.prefs.sort == .mine)
        stage.window.close()
    }

    @Test func dragReorders() async {
        let dashboard = Dashboard.demo(), stage = Stage(dashboard)
        await stage.settle()
        let before = dashboard.rows.map(\.id)
        await stage.mouse(.leftMouseDown, 300, 366)
        for y in stride(from: 371.0, through: 526, by: 15) { await stage.mouse(.leftMouseDragged, 340, y) }
        await stage.settle(); stage.shoot("dragging")
        #expect(dashboard.rows.map(\.id) == before)
        await stage.mouse(.leftMouseUp, 340, 526)
        await stage.settle(); stage.shoot("dropped")
        #expect(dashboard.rows.map(\.id) == [before[1], before[2], before[0]] + before[3...])
        #expect(dashboard.prefs.sort == .mine)
        stage.window.close()
    }

    @Test func escapeCancels() async {
        let dashboard = Dashboard.demo(), stage = Stage(dashboard)
        await stage.settle()
        let before = dashboard.rows.map(\.id)
        await stage.mouse(.leftMouseDown, 300, 366)
        for y in stride(from: 371.0, through: 526, by: 15) { await stage.mouse(.leftMouseDragged, 300, y) }
        await stage.key(53, "\u{1b}")
        await stage.mouse(.leftMouseDragged, 300, 554)
        await stage.mouse(.leftMouseUp, 300, 554)
        await stage.settle()
        #expect(dashboard.rows.map(\.id) == before)
        #expect(dashboard.prefs.sort == .least)
        #expect(dashboard.open == nil)
        stage.window.close()
    }

    @Test func keysMoveAndOpen() async {
        let dashboard = Dashboard.demo(), stage = Stage(dashboard)
        stage.window.makeKey()
        await stage.settle()
        let before = dashboard.rows.map(\.id)
        await stage.click(300, 366)
        await stage.click(300, 366)
        await stage.key(125, "\u{F701}", [.option, .function, .numericPad])
        stage.shoot("keys")
        #expect(dashboard.rows.map(\.id).prefix(2) == [before[1], before[0]])
        await stage.key(49, " ")
        #expect(dashboard.open == before[0])
        stage.window.close()
    }

    @Test func introductionShowsOnce() async {
        let dashboard = Dashboard.demo(), stage = Stage(dashboard, introduced: false)
        await stage.settle()
        // The cat and the title are both about the lowest tool.
        #expect(dashboard.numberInMenuBar)
        await stage.click(740, 82)
        #expect(dashboard.prefs.introduced)
        stage.window.close()
    }

    /// Said before the line about the cat, and only until one of its buttons is clicked.
    @Test(arguments: [(748.0, true), (668, false)]) func usageNoticeShowsOnce(_ x: Double, _ shares: Bool) async {
        let dashboard = Dashboard.demo(), stage = Stage(dashboard, introduced: false, told: false)
        await stage.settle()
        #expect(dashboard.prefs.shareUsage)
        await stage.click(x, 82)
        #expect(dashboard.prefs.toldAboutUsage && dashboard.prefs.shareUsage == shares && !dashboard.prefs.introduced)
        // The line about the cat takes its place
        await stage.click(740, 82)
        #expect(dashboard.prefs.introduced)
        stage.window.close()
    }

    @Test func headerSaysWhatTheNumberCovers() {
        let dashboard = Dashboard.demo()
        #expect(dashboard.note == nil && dashboard.headline == ("Claude is lowest, with 14% left this week",
            "It may run out Thursday morning, and Grok Bot on Friday or Saturday"))
        let all = dashboard.headline
        dashboard.filter = .hourly
        #expect(dashboard.headline == all)
        dashboard.filter = .all
        dashboard.prefs.mode = .average
        #expect(dashboard.headline == ("61% left across your 6 AI tools",
            "Claude may run out Thursday morning, and Grok Bot on Friday or Saturday"))
        dashboard.prefs.mode = .one
        dashboard.prefs.chosen = Service.codex.rawValue
        #expect(dashboard.headline.0 == "71% left on ChatGPT" && !dashboard.numberInMenuBar)
        let rows = Dashboard.demo().tools
        #expect(custom([rows[0]]).headline == ("14% left on Claude", "It may run out Thursday morning"))
        #expect(custom([rows[0]]).total == "14% left on Claude")
        var used = Dashboard.demo().tools[0]
        used.state = .needsSignIn
        #expect(custom([used] + rows[1...]).total.hasSuffix("across 5 of your 6 AI tools"))
        #expect(custom([used]).note?.0 == "Sign in to see what’s left")
    }

    @Test func signInButton() async {
        var rows = Dashboard.demo().tools
        rows[0].state = .needsSignIn
        var asked: Account?
        let stage = Stage(custom([rows[0]]), onSignIn: { asked = $0 })
        await stage.settle()
        await stage.click(740, 365)
        #expect(asked == .claude)
        stage.window.close()
    }
}
}
