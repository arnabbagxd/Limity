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
            dashboard.save(perplexity(0))
            #expect(dashboard.share == share && MenuBarStatus(dashboard).label == label && dashboard.total == total)
            #expect(!dashboard.tools.contains { $0.id == "p" } && !dashboard.rows.contains { $0.id == "p" })
        }
        let alone = emptyBoard([perplexity()])
        #expect(alone.share == nil && alone.menuText == "–")
        #expect(alone.note?.0 == "You update Perplexity yourself")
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

    @Test func dates() {
        let clock = WallClock(zone: .autoupdatingCurrent, twentyFour: false)
        let nine = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 9))!
        #expect(HandWords.date(nine, now: now, clock: clock) == "Fri 1 January, 9:00 AM")
        #expect(HandWords.date(nine + 1800, now: now, comma: " at ", clock: clock) == "Fri 1 January at 9:30 AM")
        #expect(HandWords.date(nine, now: now, clock: WallClock(zone: .autoupdatingCurrent, twentyFour: true)) == "Fri 1 January, 09:00")
        #expect(HandWords.date(nine + 365 * 86400, now: now, clock: clock) == "Sat 1 January 2028, 9:00 AM")
    }

    // MARK: Order

    @Test func sharesOneOrder() {
        let demo = Dashboard.demo()
        // An order saved before tools typed in by hand could move
        demo.prefs.order = ["Muse", "Claude"]
        demo.prefs.sort = .mine
        var suno = perplexity(); suno.id = "q"; suno.name = "Suno"
        demo.prefs.byHand = [perplexity(), suno]
        #expect(demo.items.map(\.id).prefix(2) == ["Muse", "Claude"] && demo.items.map(\.id).suffix(2) == ["p", "q"])
        demo.prefs.sort = .least
        let read = demo.rows.map(\.id)
        #expect(demo.items.map(\.id) == read + ["p", "q"])
        let share = demo.share
        demo.move("q", to: 1)
        #expect(demo.prefs.sort == .mine && demo.items.map(\.id) == [read[0], "q"] + read[1...] + ["p"])
        #expect(demo.rows.map(\.id) == read && demo.share == share)
        // A filter hides some, and they keep their places
        demo.filter = .weekly
        #expect(!demo.items.contains { $0.id == "q" })
        demo.move(demo.items[0].id, to: 1)
        demo.filter = .all
        #expect(demo.items[1].id == "q")
        demo.prefs.sort = .name
        #expect(demo.items.map(\.id).suffix(2) == ["p", "q"])
    }

    // MARK: Alerts

    @Test func alertsOncePerPeriod() {
        let defaults = MemoryDefaults(suiteName: "limits2.none")!
        func review(_ tool: HandTool, _ at: Date = now, _ choices: Alerts.Choices = .all) -> [AlertEvent] {
            Alerts(defaults).review(byHand: [tool], choices, now: at) // a new one each time, as after a relaunch
        }
        #expect(review(perplexity(0.5)).isEmpty)
        #expect(review(perplexity(0.2), now, .init()).isEmpty)
        let low = review(perplexity(0.2))
        #expect(low.map(\.kind) == [.low] && low[0].title == "Perplexity has 20% left this month" && low[0].hand == "p")
        #expect(review(perplexity(0.1)).isEmpty && review(perplexity(0.1, resets: 10 * 24)).isEmpty)
        #expect(review(perplexity(0)).map(\.kind) == [.out] && review(perplexity(0)).isEmpty)
        let later = now + 10 * 86400
        let reset = review(perplexity(0), later)
        #expect(reset.map(\.title) == ["Perplexity has reset"] && reset[0].text == "Type in what’s left now")
        #expect(review(perplexity(0), later).isEmpty)
        // The next period starts fresh
        #expect(review(perplexity(0.1, resets: 30 * 24), later).map(\.kind) == [.low])
        #expect(review(perplexity(0.1, resets: 30 * 24), now + 31 * 86400, .init(low: true)).isEmpty)
        #expect(review(perplexity(0.1, resets: 30 * 24), now + 32 * 86400).isEmpty)
    }

    @Test func balanceAlertsAgainOnceFilledUp() {
        let alerts = Alerts(MemoryDefaults(suiteName: "limits2.none")!)
        func kinds(_ left: Double) -> [AlertEvent.Kind] { alerts.review(byHand: [perplexity(left, period: .never)], .all, now: now).map(\.kind) }
        #expect(kinds(0.1) == [.low] && kinds(0.05).isEmpty && kinds(1).isEmpty && kinds(0) == [.out])
    }

    @Test func alertsOpenTheToolsPage() {
        let demo = Dashboard.demo(), event = AlertEvent.reset(perplexity())
        #expect(demo.screen(for: [event]) == .tool("p"))
        #expect(demo.screen(for: [event] + demo.sampleAlerts().prefix(1)) == .overview)
        #expect(AlertEvent.summary([event, event]).title == "2 tools have reset")
        var saves = 0
        demo.saved = { saves += 1 }
        demo.save(perplexity()); demo.save(perplexity(0.1))
        #expect(saves == 2)
    }

    @Test func menuBarPicker() {
        let demo = Dashboard.demo(), menu = ToolMenu.make(demo)
        #expect(menu.items.map { $0.attributedTitle?.string ?? "" }.first == "Claude\t14%")
        #expect(menu.items.count == demo.tools.count && menu.items.allSatisfy { $0.image != nil } && menu.items.filter { $0.state == .on }.count == 1)
        menu.performActionForItem(at: 1)
        #expect(demo.prefs.chosen == demo.tools[1].id)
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
        // Heading, filter, the suggestion while Claude is low, column names, the new row and the footer
        let chrome: CGFloat = 40 + 32 + 40 + 20 + 32 + 40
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
        #expect(none.rows.isEmpty && none.suggestion == nil && height(none) == chrome)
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
        board.prefs.introduced = true; board.prefs.toldAboutUsage = true
        let full = Dashboard.demo()
        full.prefs.introduced = true; full.prefs.toldAboutUsage = true
        full.prefs.byHand = [perplexity(), low, due, credit]
        let columns = WindowColumns(width: 800, compact: false, filter: .all), small = WindowColumns(width: 640, compact: true, filter: .all)
        func rows(_ columns: WindowColumns) -> some View {
            VStack(spacing: 0) { ForEach(full.byHand) { HandRow(tool: $0, columns: columns, now: now, average: full.average) {} } }
        }
        // The page scrolls, so it needs a size of its own.
        func add(_ board: Dashboard, editing: HandTool? = nil, search: String = "") -> AnyView {
            AnyView(AddToolView(dashboard: board, editing: editing, search: search).frame(width: 640, height: 600))
        }
        let views: [(String, AnyView)] = [
            ("search", add(board, search: "Perplexity")),
            ("search-many", add(full, search: "su")),
            ("search-own", add(board, search: "Zzyx helper")),
            ("search-readable", add(board, search: "Claude")),
            ("search-cursor", add(board, search: "cursor")),
            ("popover-plain", AnyView(PopoverView(dashboard: board).background(Theme.window))),
            ("search-empty", add(board)),
            ("form", add(full, editing: perplexity())),
            ("form-due", add(full, editing: due)),
            ("form-credit", add(full, editing: credit)),
            ("window-rows", AnyView(rows(columns).frame(width: 800).background(Theme.window))),
            ("window-rows-small", AnyView(rows(small).frame(width: 640).background(Theme.window))),
            ("main", AnyView(MainWindow(dashboard: full).frame(width: 800, height: 900))),
            ("popover", AnyView(PopoverView(dashboard: full, maxHeight: 600).background(Theme.window))),
            ("popover-form", AnyView(HandPopoverForm(tool: perplexity(), now: now, save: { _ in }, cancel: {}).background(Theme.window))),
            ("calendar", AnyView(HandCalendar(date: .constant(now + 9 * 86400)) {}.background(Theme.window))),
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
