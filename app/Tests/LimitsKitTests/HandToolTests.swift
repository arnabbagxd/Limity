import AppKit
import SwiftUI
import Testing
@testable import LimitsKit

@MainActor private let now = Dashboard.demoNow

@MainActor private func perplexity(_ left: Double = 0.8, resets: Double = 9 * 24, set: Double = -48, period: HandTool.Period = .month) -> HandTool {
    HandTool(id: "p", name: "Perplexity", library: "perplexity", period: period, left: left, setAt: now + set * 3600,
             resetsAt: period == .never ? nil : now + resets * 3600, usagePage: "https://www.perplexity.ai/account/usage")
}

@MainActor private func emptyBoard(_ tools: [HandTool]) -> Dashboard {
    let base = Dashboard.demo()
    base.prefs.byHand = tools
    return Dashboard(store: base.store, prefs: base.prefs, history: base.history, demo: [])
}

@MainActor @Suite struct HandToolTests {
    // MARK: Saving

    @Test func survivesRelaunch() throws {
        let name = "limits2.hand." + UUID().uuidString, defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let base = Dashboard.demo()
        func launch() -> Dashboard { Dashboard(store: base.store, prefs: Prefs(defaults), history: base.history) }

        launch().save(perplexity())
        #expect(launch().prefs.byHand == [perplexity()])
        launch().save(perplexity(0.5))
        #expect(launch().prefs.byHand.map(\.left) == [0.5])
        var other = perplexity(); other.id = "q"; other.name = "Suno"
        launch().save(other)
        #expect(launch().prefs.byHand.map(\.name) == ["Perplexity", "Suno"])
        launch().remove(perplexity())
        #expect(launch().prefs.byHand.map(\.id) == ["q"])
    }

    @Test func sampleDataIsNeverWritten() {
        let dashboard = Dashboard.demo(prefs: Prefs(ForgetfulDefaults.make()))
        dashboard.save(perplexity())
        #expect(dashboard.byHand.count == 1)
        #expect(Prefs(ForgetfulDefaults.make()).byHand.isEmpty)
        #expect(UserDefaults(suiteName: "limits2.none")?.data(forKey: "byHand") == nil)
    }

    @Test func damagedEntriesDontTakeTheOthersAlong() throws {
        var wrong = perplexity(7); wrong.id = "wrong"
        var endless = perplexity(); endless.id = "endless"; endless.resetsAt = nil
        let good = String(decoding: try JSONEncoder().encode([perplexity(), wrong, endless, perplexity()]), as: UTF8.self)
        let mixed = Data(("[{\"id\":3}," + good.dropFirst()).utf8)
        #expect(HandTool.decode(mixed) == [perplexity()])
        #expect(HandTool.decode(Data("no".utf8)).isEmpty && HandTool.decode(nil).isEmpty)
    }

    // MARK: The reset rule

    @Test func numberIsDroppedAfterItsReset() {
        let tool = perplexity(resets: 1)
        #expect(tool.window(now)?.remaining.share == 0.8)
        #expect(tool.window(now + 3599) != nil)
        #expect(tool.due(now + 3600) && tool.window(now + 3600) == nil)
        #expect(HandWords.sentence(tool, now: now + 3600).contains("needs updating"))
        #expect(!HandWords.sentence(tool, now: now + 3600).contains("%"))
        #expect(perplexity(period: .never).window(now + 400 * 86400) != nil)
    }

    @Test func updatingAfterAResetStartsEmpty() throws {
        let tool = perplexity(resets: -24 * 40, set: -24 * 60)
        var draft = HandDraft(tool, now: now)
        #expect(draft.left.isEmpty && draft.reset > now && draft.reset < now + 32 * 86400)
        #expect(draft.tool(at: now) == nil)
        draft.left = "100%"
        let next = try #require(draft.tool(at: now))
        #expect(next.id == tool.id && next.left == 1 && next.setAt == now && !next.due(now))
        // Before the reset, the old values are there to change.
        let early = HandDraft(perplexity(0.125), now: now)
        #expect(early.left == "12.5%" && early.reset == perplexity().resetsAt)
        #expect(HandDraft(perplexity(resets: -9e5, period: .hours), now: now).reset.timeIntervalSince(now) <= 5 * 3600)
    }

    // MARK: The form

    @Test func pickingFillsTheForm() throws {
        let suno = HandDraft(name: "suno", tool: Library.tool("suno"), now: now)
        #expect(suno.name == "Suno" && suno.period == .month && suno.usagePage == "suno.com/account" && suno.left.isEmpty)
        #expect(suno.reset > now + 27 * 86400)
        // The maker doesn't say, so neither does the form.
        #expect(HandDraft(name: "", tool: Library.tool("deepseek"), now: now).period == nil)
        #expect(HandDraft(name: "", tool: Library.tool("openrouter"), now: now).period == .never)
        var own = HandDraft(name: "  My model ", tool: nil, now: now)
        own.left = "40"
        #expect(own.name == "My model" && own.tool(at: now) == nil)
        own.period = .week
        let saved = try #require(own.tool(at: now))
        #expect(saved.tool == nil && saved.left == 0.4 && saved.usagePage == nil && saved.resetsAt == now + 7 * 86400)
    }

    @Test func aChosenDateStays() {
        var draft = HandDraft(name: "A", tool: nil, now: now)
        draft.period = .day
        #expect(draft.reset == now + 86400)
        draft.period = .hours
        #expect(draft.reset == now + 5 * 3600)
        draft.reset = now + 7200
        draft.period = .week
        #expect(draft.reset == now + 7200)
        draft.reset = now - 60
        #expect(draft.problem != nil)
    }

    @Test(arguments: [("80", 0.8), ("80%", 0.8), (" 12,5 %", 0.125), ("0", 0), ("100", 1), ("101", nil), ("-1", nil),
                      ("", nil), ("most", nil), ("1e1", nil), ("8 0", nil)] as [(String, Double?)])
    func percentages(text: String, share: Double?) { #expect(HandDraft.share(text) == share) }

    @Test(arguments: [("perplexity.ai/settings", "https://perplexity.ai/settings"), (" https://a.b ", "https://a.b"),
                      ("javascript:alert(1)", nil), ("file:///etc/hosts", nil), ("ftp://a.b", nil), ("settings", nil),
                      ("https://me:x@a.b", nil), ("a b.c", nil), ("", nil)] as [(String, String?)])
    func addresses(text: String, url: String?) { #expect(HandDraft.url(text)?.absoluteString == url) }

    // MARK: The cat's number

    @Test func neverCountsInTheMenuBar() {
        for mode in MenuBarMode.allCases {
            let dashboard = Dashboard.demo()
            dashboard.prefs.mode = mode; dashboard.prefs.chosen = "p"
            let share = dashboard.share, label = MenuBarStatus(dashboard).label, total = dashboard.total
            let headline = dashboard.headline
            dashboard.save(perplexity(0))
            #expect(dashboard.share == share && MenuBarStatus(dashboard).label == label && dashboard.total == total)
            #expect(dashboard.headline == headline)
            #expect(!dashboard.tools.contains { $0.id == "p" } && !dashboard.rows.contains { $0.id == "p" })
        }
        let alone = emptyBoard([perplexity()])
        #expect(alone.share == nil && alone.menuText == "–")
        #expect(alone.headline == "You update Perplexity yourself")
    }

    @Test func filters() {
        let dashboard = Dashboard.demo()
        dashboard.prefs.byHand = HandTool.Period.allCases.map { var tool = perplexity(period: $0); tool.id = $0.rawValue; return tool }
        #expect(dashboard.byHand.count == 5)
        for (filter, period) in [(LimitFilter.hourly, HandTool.Period.hours), (.daily, .day), (.weekly, .week)] {
            dashboard.filter = filter
            #expect(dashboard.byHand.map(\.period) == [period])
        }
    }

    @Test func words() {
        #expect(HandWords.age(perplexity(), now: now) == "You set this 2 days ago")
        #expect(HandWords.age(perplexity(set: -1), now: now) == "You set this today")
        #expect(HandWords.age(perplexity(set: -24), now: now) == "You set this yesterday")
        #expect(HandWords.sentence(perplexity(), now: now).hasPrefix("Perplexity, entered by you, 80% left, resets "))
    }

    @Test func saysWhyAToolIsListed() throws {
        #expect(Library.otherName("cursor", of: try #require(Library.tool("grok-build"))) == "Cursor")
        #expect(Library.otherName("perplex", of: try #require(Library.tool("perplexity"))) == nil)
        #expect(Library.otherName("perplexty", of: try #require(Library.tool("perplexity"))) == nil)
    }

    /// The "Add a tool" row makes the popover 32 taller, until it is as tall as it may be.
    @Test func popoverHeights() {
        _ = NSApplication.shared
        func height(_ dashboard: Dashboard) -> CGFloat { NSHostingView(rootView: PopoverView(dashboard: dashboard)).fittingSize.height }
        // Heading, filter, column names, the new row and the footer
        let chrome: CGFloat = 48 + 32 + 20 + 32 + 40
        let six = Dashboard.demo()
        #expect(height(six) == chrome + 240)
        six.filter = .hourly
        #expect(height(six) == chrome + CGFloat(six.rows.count * 40))
        six.filter = .all
        six.prefs.byHand = (0..<4).map { var tool = perplexity(); tool.id = "\($0)"; return tool }
        #expect(height(six) == PopoverView.tallest)
        let none = Dashboard.demo()
        none.prefs.hidden = Set(none.tools.filter { $0.short?.daily != true }.map(\.service.rawValue))
        none.filter = .hourly
        #expect(none.rows.isEmpty && height(none) == chrome + 40)
    }

    @Test func everyReadableToolIsInTheLibrary() {
        #expect(Set(Library.tools.compactMap(\.service)) == Set(Service.allCases))
    }

    // MARK: Pictures

    /// Set HAND_SHOTS to a folder to get pictures of every screen.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["HAND_SHOTS"] != nil))
    func pictures() async throws {
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["HAND_SHOTS"]!)
        var low = perplexity(0.15, resets: 20, set: -2, period: .day); low.id = "low"; low.name = "Suno"; low.library = "suno"
        var due = perplexity(resets: -30, period: .week); due.id = "due"; due.name = "My own model"; due.library = nil
        var credit = perplexity(0.4, period: .never); credit.id = "credit"; credit.name = "OpenRouter"; credit.library = "openrouter"
        let board = Dashboard.demo()
        board.prefs.introduced = true
        let full = Dashboard.demo()
        full.prefs.introduced = true
        full.prefs.byHand = [perplexity(), low, due, credit]
        let columns = WindowColumns(width: 800, compact: false, filter: .all), small = WindowColumns(width: 640, compact: true, filter: .all)
        let views: [(String, AnyView)] = [
            ("search", AnyView(AddToolView(dashboard: board, search: "Perplexity"))),
            ("search-many", AnyView(AddToolView(dashboard: full, search: "su"))),
            ("search-own", AnyView(AddToolView(dashboard: board, search: "Zzyx helper"))),
            ("search-readable", AnyView(AddToolView(dashboard: board, search: "Claude"))),
            ("search-cursor", AnyView(AddToolView(dashboard: board, search: "cursor"))),
            ("popover-plain", AnyView(PopoverView(dashboard: board).background(Theme.window))),
            ("search-empty", AnyView(AddToolView(dashboard: board))),
            ("form", AnyView(AddToolView(dashboard: full, editing: perplexity()))),
            ("form-due", AnyView(AddToolView(dashboard: full, editing: due))),
            ("form-credit", AnyView(AddToolView(dashboard: full, editing: credit))),
            ("connect", AnyView(ConnectView(dashboard: full, showAll: true))),
            ("window-rows", AnyView(HandSection(dashboard: full, columns: columns).frame(width: 800).background(Theme.window))),
            ("window-rows-small", AnyView(HandSection(dashboard: full, columns: small).frame(width: 640).background(Theme.window))),
            ("main", AnyView(MainWindow(dashboard: full).frame(width: 800, height: 900))),
            ("popover", AnyView(PopoverView(dashboard: full, maxHeight: 600).background(Theme.window))),
            ("popover-form", AnyView(HandPopoverForm(tool: perplexity(), now: now, save: { _ in }, cancel: {}).background(Theme.window))),
            ("popover-alone", AnyView(PopoverView(dashboard: emptyBoard([perplexity(), due])).background(Theme.window))),
        ]
        for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            for (title, content) in views {
                let view = NSHostingView(rootView: content)
                view.appearance = NSAppearance(named: look)
                view.frame.size = view.fittingSize
                let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
                window.appearance = view.appearance
                window.contentView = view
                view.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(60))
                view.frame.size = view.fittingSize
                view.layoutSubtreeIfNeeded()
                let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: image)
                try image.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "\(title)-\(name).png"))
            }
        }
    }
}
