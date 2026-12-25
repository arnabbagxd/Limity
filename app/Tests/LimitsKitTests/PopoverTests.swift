import AppKit
import SwiftUI
import Testing
@testable import LimitsKit

@Test func popoverReorderMaths() {
    var move = PopoverReorder(count: 5, from: 1, rowHeight: 56)
    #expect(move.target == 1 && (0..<5).allSatisfy { move.offset($0) == 0 })
    move.pointer = 27
    #expect(move.target == 1 && move.offset(1) == 27)
    move.pointer = 115
    #expect(move.target == 3)
    #expect((0..<5).map(move.offset) == [0, 115, -56, -56, 0])
    move.pointer = 9000
    #expect(move.target == 4 && move.offset(1) == 168)
    move.pointer = -9000
    #expect(move.target == 0 && move.offset(1) == -56 && move.offset(0) == 56 && move.offset(2) == 0)
    #expect(PopoverReorder(count: 1, from: 0, rowHeight: 56, pointer: 40).target == 0)
}

@MainActor private func window(_ name: String, _ share: Double, _ hours: Double?) -> LimitsKit.Window {
    try! LimitsKit.Window(name, .fraction(share), hours.map { Dashboard.demoNow + $0 * 3600 })
}

@MainActor private func board(_ rows: [ToolRow]) -> Dashboard {
    let scratch = FileManager.default.temporaryDirectory.appending(path: "limits2-popover-" + UUID().uuidString)
    let store = Store(file: scratch.appending(path: "status.json"))
    store.now = Dashboard.demoNow
    return Dashboard(store: store, prefs: .scratch(), history: History(file: scratch.appending(path: "history.json")), demo: rows)
}

@MainActor private func problems() -> [ToolRow] {
    var rows = Dashboard.demo().tools
    func edit(_ service: Service, _ change: (inout ToolRow) -> Void) {
        change(&rows[rows.firstIndex { $0.service == service }!])
    }
    edit(.claude) { $0.long = window("Weekly", 0, 26.83); $0.outlook = .usedUp(until: $0.long?.resetsAt) }
    edit(.codex) { $0.state = .stale(.web, since: Dashboard.demoNow - 90 * 60) }
    edit(.gemini) { $0.state = .needsSignIn }
    edit(.grok) { $0.state = .checking; $0.long = nil; $0.outlook = .unknown("") }
    return rows
}

@MainActor @Test func popoverWords() {
    let now = Dashboard.demoNow
    var row = Dashboard.demo().tools.first { $0.service == .claude }!
    #expect(PopoverText(row: row, now: now).line.warns)
    #expect(!PopoverText(row: row, now: now, filter: .hourly).line.warns)
    #expect(PopoverText(row: row, now: now).extras.count == 2)
    #expect(PopoverText(row: row, now: now).spoken.contains("Weekly 14% left"))
    #expect(!PopoverText(row: row, now: now, filter: .hourly).spoken.contains("Weekly"))

    let gemini = Dashboard.demo().tools.first { $0.service == .gemini }!
    #expect(PopoverText(row: gemini, now: now, filter: .hourly).line.text == "Starts when you use it")
    var credit = gemini
    credit.short = nil; credit.long = window("Credit", 1, nil)
    #expect(PopoverText(row: credit, now: now).line.text == "Not started")

    row.state = .stale(.web, since: now - 60)
    #expect(PopoverText(row: row, now: now).line.text.hasPrefix("Offline, last read "))
    #expect(PopoverText(row: row, now: now).dimmed && !PopoverText(row: row, now: now).line.warns)
    row.state = .stale(.timeout, since: now - 60)
    #expect(PopoverText(row: row, now: now).line.text.hasPrefix("Last read "))
    row.state = .needsSignIn
    #expect(PopoverText(row: row, now: now).line.text == "Sign-in expired" && PopoverText(row: row, now: now).outdated)
    row.short = nil; row.long = nil
    #expect(PopoverText(row: row, now: now).line.text == "Not signed in")
    #expect(!PopoverText(row: row, now: now).outdated)
    row.state = .failed(.timeout)
    #expect(PopoverText(row: row, now: now).action == .retry)
    row.state = .failed(.challenge)
    #expect(PopoverText(row: row, now: now).action == .retry)
    row.state = .ok; row.long = window("Weekly", 0.4, -1)
    #expect(PopoverText(row: row, now: now).line.text == "Has reset since last read")
    row.short = window("5 hours", 0.6, 2); row.long = window("Weekly", 0, 26.83)
    #expect(PopoverText(row: row, now: now, filter: .hourly).line.text.hasPrefix("Back Thu "))
    #expect(problems().filter { PopoverText(row: $0, now: now).outdated }.count == 2)
}

/// An offscreen window holding the popover, to measure, draw and click.
@MainActor private final class Stage {
    let window: NSWindow, host: NSHostingView<PopoverView>
    init(_ view: PopoverView, dark: Bool = true) async {
        _ = NSApplication.shared
        host = NSHostingView(rootView: view)
        window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 320, height: 800), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.orderBack(nil)
        await settle()
        window.setContentSize(host.fittingSize)
        await settle()
    }
    var size: NSSize { host.fittingSize }
    private func step() { RunLoop.main.run(until: Date() + 0.002) }
    /// Runs the window in short steps, so tests that wait on the main actor aren't held up.
    func settle(_ seconds: Double = 0.05) async {
        let end = Date() + seconds
        repeat {
            step()
            try? await Task.sleep(for: .milliseconds(5))
        } while Date() < end
    }

    func mouse(_ type: NSEvent.EventType, x: CGFloat, y: CGFloat) async {
        let event = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: host.bounds.height - y), modifierFlags: [],
                                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                       context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
        window.sendEvent(event)
        await settle(0.03)
    }
    func key(_ code: UInt16, _ characters: String, _ flags: NSEvent.ModifierFlags = []) async {
        let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                     windowNumber: window.windowNumber, context: nil, characters: characters,
                                     charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
        // Event monitors only see what goes through the app, and the app won't pass keys to a window that isn't key.
        if code == 53 { NSApp.sendEvent(event) } else { window.sendEvent(event) }
        await settle(0.03)
    }
    /// Saved only when POPOVER_SHOTS names a folder.
    func shot(_ name: String) {
        guard let folder = ProcessInfo.processInfo.environment["POPOVER_SHOTS"] else { return }
        let image = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
        host.cacheDisplay(in: host.bounds, to: image)
        try? image.representation(using: .png, properties: [:])?.write(to: URL(filePath: folder).appending(path: name + ".png"))
    }
}

/// Header, filter, column labels, "Add a tool" and footer
private let chrome: CGFloat = 40 + 32 + 20 + 32 + 40
/// The line that suggests another tool. The sample has it, because Claude is low.
private let tip = PopoverView.tipHeight

@MainActor @Suite(.serialized) struct PopoverStage {
    @Test func sizes() async {
        for dark in [true, false] {
            let stage = await Stage(PopoverView(dashboard: .demo()), dark: dark)
            #expect(stage.size == NSSize(width: 320, height: chrome + tip + 6 * 40))
            stage.shot(dark ? "demo-dark" : "demo-light")
            await Stage(PopoverView(dashboard: board(problems())), dark: dark).shot(dark ? "problems-dark" : "problems-light")
        }
        let demo = Dashboard.demo(), stage = await Stage(PopoverView(dashboard: demo))
        demo.prefs.hidden = ["Muse"]
        await stage.settle()
        #expect(stage.size.height == chrome + tip + 5 * 40)
        demo.filter = .daily
        await stage.settle()
        #expect(stage.size == NSSize(width: 320, height: chrome + tip + 40))
        demo.prefs.hidden = ["Claude Duet"]
        await stage.settle()
        #expect(stage.size == NSSize(width: 320, height: chrome + tip + 40))
        stage.window.setContentSize(stage.size); await stage.settle(); stage.shot("no-daily")
        demo.filter = .hourly
        await stage.settle(); stage.window.setContentSize(stage.size); await stage.settle(); stage.shot("hourly")
    }

    @Test func scrollsAndEmpty() async {
        let twelve = (0..<12).map { index in
            let base = Dashboard.demo().tools[index % 6]
            var row = ToolRow(id: "\(index)", service: base.service, name: base.name)
            row.short = base.short; row.long = base.long; row.outlook = base.outlook
            return row
        }
        let long = await Stage(PopoverView(dashboard: board(twelve), maxHeight: 460))
        #expect(long.size == NSSize(width: 320, height: 460))
        long.shot("twelve")
        // The only tool signing out isn't the same as having none: it needs its row and "Sign in".
        let out = await Stage(PopoverView(dashboard: board([ToolRow(id: "Muse", service: .muse, name: "Muse", state: .needsSignIn)])))
        #expect(out.size.height == chrome + 40)
        out.shot("signed-out")
        var connects = 0
        let empty = await Stage(PopoverView(dashboard: board([]), openConnect: { connects += 1 }))
        #expect(empty.size.width == 320 && empty.size.height < 290)
        empty.shot("empty")
        await empty.mouse(.leftMouseDown, x: 160, y: 194); await empty.mouse(.leftMouseUp, x: 160, y: 194)
        #expect(connects == 1)
    }

    /// Middle of a row, measured from the top of the popover
    private func y(_ index: Int, tip: CGFloat = PopoverView.tipHeight) -> CGFloat { 92 + tip + 40 * CGFloat(index) + 20 }

    @Test func clickOpens() async {
        let demo = Dashboard.demo()
        var opened = 0
        let stage = await Stage(PopoverView(dashboard: demo, openWindow: { opened += 1 }))
        await stage.mouse(.leftMouseDown, x: 120, y: y(1)); await stage.mouse(.leftMouseUp, x: 120, y: y(1))
        #expect(opened == 1 && demo.open == demo.rows[1].id)
        await stage.mouse(.leftMouseDown, x: 123, y: 60); await stage.mouse(.leftMouseUp, x: 123, y: 60)
        #expect(demo.filter == .hourly)
    }

    @Test func suggestionOpensTheTool() async {
        var tools: [String] = []
        let stage = await Stage(PopoverView(dashboard: .demo(), openTool: { tools.append($0) }))
        await stage.mouse(.leftMouseDown, x: 160, y: 88); await stage.mouse(.leftMouseUp, x: 160, y: 88)
        #expect(tools == ["Muse"])
    }

    @Test func addRow() async {
        let demo = Dashboard.demo()
        var opened = 0, connects = 0
        let stage = await Stage(PopoverView(dashboard: demo, openWindow: { opened += 1 }, openConnect: { connects += 1 }))
        func click(_ x: CGFloat, _ y: CGFloat) async { await stage.mouse(.leftMouseDown, x: x, y: y); await stage.mouse(.leftMouseUp, x: x, y: y) }
        await click(300, tip + 100 + 6 * 40 + 16)
        #expect(connects == 1 && opened == 0)
        // Down from the last tool reaches it, and Return presses it.
        await click(120, y(5))
        #expect(opened == 1)
        await stage.key(125, "\u{F701}", [.function, .numericPad])
        await stage.key(36, "\r")
        #expect(connects == 2 && opened == 1)
        // Also there when the filter shows no tool
        demo.prefs.hidden = ["Claude Duet"]; demo.filter = .daily
        await stage.settle(); stage.window.setContentSize(stage.size); await stage.settle()
        await click(120, stage.size.height - 40 - 16)
        #expect(connects == 3)
    }

    @Test func handToolUpdatesInPlace() async {
        let demo = Dashboard.demo()
        demo.save(HandTool(name: "Suno", library: "suno", period: .month, left: 0.8, setAt: demo.now, resetsAt: demo.now + 86400))
        let stage = await Stage(PopoverView(dashboard: demo)), full = stage.size.height
        #expect(full == chrome + tip + 7 * 40)
        await stage.mouse(.leftMouseDown, x: 275, y: y(6)); await stage.mouse(.leftMouseUp, x: 275, y: y(6))
        await stage.settle(0.1)
        #expect(stage.size.height < 200)
        await stage.settle(); stage.window.setContentSize(stage.size); await stage.settle()
        await stage.mouse(.leftMouseDown, x: 285, y: stage.size.height - 24); await stage.mouse(.leftMouseUp, x: 285, y: stage.size.height - 24)
        await stage.settle(0.1)
        #expect(stage.size.height == full && demo.prefs.byHand.count == 1)
    }

    @Test func signInButton() async {
        let bad = board(problems()), index = bad.rows.firstIndex { $0.service == .gemini }!
        var asked: [Account] = [], opened = 0
        let tip = bad.suggestion == nil ? 0 : tip
        let stage = await Stage(PopoverView(dashboard: bad, openWindow: { opened += 1 }, onSignIn: { asked.append($0) }))
        await stage.mouse(.leftMouseDown, x: 275, y: y(index, tip: tip)); await stage.mouse(.leftMouseUp, x: 275, y: y(index, tip: tip))
        #expect(asked == [.gemini] && opened == 0)
    }

    @Test func dragReorders() async {
        let demo = Dashboard.demo(), before = demo.rows.map(\.id)
        let stage = await Stage(PopoverView(dashboard: demo))
        func pull(_ from: Int, _ distance: CGFloat) async {
            await stage.mouse(.leftMouseDown, x: 120, y: y(from))
            for step in 1...8 { await stage.mouse(.leftMouseDragged, x: 140, y: y(from) + distance * CGFloat(step) / 8) }
        }
        await pull(0, 86)
        await stage.settle(0.3); stage.shot("dragging")
        #expect(demo.rows.map(\.id) == before)
        await stage.key(53, "\u{1b}")
        await stage.mouse(.leftMouseDragged, x: 140, y: y(0) + 94); await stage.mouse(.leftMouseUp, x: 140, y: y(0) + 94)
        #expect(demo.rows.map(\.id) == before && demo.prefs.sort == .least)

        await pull(0, 86)
        await stage.mouse(.leftMouseUp, x: 140, y: y(0) + 86)
        #expect(demo.rows.map(\.id) == [before[1], before[2], before[0]] + before[3...])
        #expect(demo.prefs.sort == .mine)
        await stage.settle(0.4); stage.shot("dropped")
    }

    @Test func handToolDragsAndMovesWithTheOthers() async {
        let demo = Dashboard.demo()
        demo.save(HandTool(id: "hand", name: "Suno", library: "suno", period: .month, left: 0.8, setAt: demo.now, resetsAt: demo.now + 86400))
        let before = demo.rows.map(\.id), share = demo.share
        let stage = await Stage(PopoverView(dashboard: demo))
        await stage.mouse(.leftMouseDown, x: 120, y: y(6))
        for step in 1...8 { await stage.mouse(.leftMouseDragged, x: 140, y: y(6) - 82 * CGFloat(step) / 8) }
        await stage.settle(0.3); stage.shot("dragging-hand")
        await stage.mouse(.leftMouseUp, x: 140, y: y(6) - 82)
        #expect(demo.items.map(\.id) == placed(before, 4) && demo.share == share)
        // Up from the tool below reaches it, and Option moves it.
        demo.prefs.order = []; demo.prefs.sort = .least
        await stage.settle(0.3)
        await stage.mouse(.leftMouseDown, x: 120, y: y(5)); await stage.mouse(.leftMouseUp, x: 120, y: y(5))
        await stage.key(125, "\u{F701}", [.function, .numericPad])
        await stage.key(126, "\u{F700}", [.option, .function, .numericPad])
        await stage.settle(0.3)
        #expect(demo.items.map(\.id) == placed(before, 5))
    }

    /// The order with the tool typed in by hand at a place
    private func placed(_ order: [String], _ place: Int) -> [String] {
        var order = order
        order.insert("hand", at: place)
        return order
    }

    @Test func optionArrowMoves() async {
        let demo = Dashboard.demo(), before = demo.rows.map(\.id)
        let stage = await Stage(PopoverView(dashboard: demo))
        await stage.mouse(.leftMouseDown, x: 120, y: y(0)); await stage.mouse(.leftMouseUp, x: 120, y: y(0))
        await stage.key(125, "\u{F701}", [.option, .function, .numericPad])
        await stage.settle(0.3); stage.shot("keyboard")
        #expect(demo.rows.map(\.id) == [before[1], before[0]] + before[2...])
        #expect(demo.prefs.sort == .mine)
    }

    /// Text on the row and on a hovered row, in both looks
    @Test func contrast() {
        func light(_ color: Color, _ look: NSAppearance) -> Double {
            var parts: [Double] = []
            look.performAsCurrentDrawingAppearance {
                let c = NSColor(color).usingColorSpace(.sRGB)!
                parts = [c.redComponent, c.greenComponent, c.blueComponent].map(Double.init)
            }
            let l = parts.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
        }
        for look in [NSAppearance(named: .darkAqua)!, NSAppearance(named: .aqua)!] {
            for back in [Theme.window, Theme.raised] {
                for text in [Theme.muted, Theme.secondary, Theme.lowText] {
                    let pair = [light(text, look), light(back, look)].sorted()
                    #expect((pair[1] + 0.05) / (pair[0] + 0.05) >= 4.5)
                }
            }
        }
    }

    /// The colors we choose ourselves, on the usual shade of the Mac's popover glass. Labels use system colors.
    @Test func contrastOnGlass() {
        func parts(_ color: Color, _ look: NSAppearance) -> [Double] {
            var out: [Double] = []
            look.performAsCurrentDrawingAppearance {
                let c = NSColor(color).usingColorSpace(.sRGB)!
                out = [c.redComponent, c.greenComponent, c.blueComponent].map(Double.init)
            }
            return out
        }
        func light(_ c: [Double]) -> Double {
            let l = c.map { $0 <= 0.04045 ? $0 / 12.92 : pow(($0 + 0.055) / 1.055, 2.4) }
            return 0.2126 * l[0] + 0.7152 * l[1] + 0.0722 * l[2]
        }
        for (name, shade) in [(NSAppearance.Name.darkAqua, 0.28), (.aqua, 0.93)] {
            let look = NSAppearance(named: name)!
            let glass = [shade, shade, shade]
            let warning = [light(parts(Theme.lowText, look)), light(glass)].sorted()
            #expect((warning[1] + 0.05) / (warning[0] + 0.05) >= 4.5, "\(name.rawValue)")
            // The selected tab is lighter than its bar and its label stays readable.
            func over(_ color: Color, _ alpha: Double, _ back: [Double]) -> [Double] { zip(parts(color, look), back).map { $0 * alpha + $1 * (1 - alpha) } }
            let dark = name == .darkAqua
            let bar = over(Theme.primary, 0.12, glass), tab = over(Theme.glassSelected, dark ? 0.1 : 1, bar)
            #expect(light(tab) > light(bar) * 1.15, "\(name.rawValue)")
            let label = [light(parts(Theme.primary, look)), light(tab)].sorted()
            #expect((label[1] + 0.05) / (label[0] + 0.05) >= 4.5, "\(name.rawValue)")
        }
    }
}
