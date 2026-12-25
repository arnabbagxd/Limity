import Foundation
import Testing
@testable import LimitsKit

private func temporary() -> URL { FileManager.default.temporaryDirectory.appending(path: "robust-\(UUID().uuidString)/saved.json") }
private func week(_ share: Double, _ name: String = "Weekly") throws -> Window { try Window(name, .fraction(share), Date() + 80 * 3600) }

/// Things that go wrong in daily use: signing out, no connection, damaged files and forms left open.
@Suite @MainActor struct RobustTests {
    private func board(_ states: [Service: ServiceState]) throws -> Dashboard {
        let file = temporary()
        var status = Status()
        for (service, state) in states { status.services[service.rawValue] = state }
        try status.save(file)
        let board = Dashboard(store: Store(file: file), prefs: Prefs(ForgetfulDefaults.make()), history: History(file: temporary()))
        board.store.included = { $0.first && states[$0.service] != nil }
        return board
    }

    @Test func oneToolIsRemembered() throws {
        let low = try Reading([week(0.3)]), high = try Reading([week(0.9)])
        let first = try board([.claude: .ready(low, failure: nil), .codex: .ready(high, failure: nil)])
        first.followOne()
        #expect(first.prefs.chosen == "Claude" && first.menuText == "30%")
        // Signed out later: no number, and never ChatGPT's.
        let later = try board([.claude: .needsSignIn(last: low), .codex: .ready(high, failure: nil)])
        later.prefs.chosen = first.prefs.chosen
        later.followOne()
        #expect(later.oneTool?.service == .claude && later.menuText == "–" && MenuBarStatus(later).label == "No reading for Claude")
    }

    @Test func antigravityStaysChosen() throws {
        let chat = ServiceState.ready(try Reading([week(0.9)]), failure: nil)
        let pools = try Reading([week(0.4, "Gemini weekly"), week(0.2, "Claude and GPT weekly")])
        for (picked, state, text) in [("Antigravity", ServiceState.ready(pools, failure: nil), "40%"),
                                      ("AntigravityGemini", .notAvailable("Not in your plan"), "–")] {
            let board = try board([.antigravity: state, .codex: chat])
            board.prefs.mode = .one
            board.prefs.chosen = picked
            #expect(board.oneTool?.service == .antigravity && board.has(.tool(picked)))
            #expect(board.menuText == text)
        }
    }

    @Test func oldNumbersOfflineSaySo() throws {
        func state(_ age: Double, online: Bool) throws -> RowState {
            let board = try board([.claude: .ready(try Reading([week(0.6)], at: Date() - age), failure: nil)])
            if online { board.store.connectivity(true) }
            defer { board.store.connectivity(false) }
            return board.tools[0].state
        }
        #expect(try state(300, online: false) == .ok)
        if case .stale(.web, _) = try state(3 * 3600, online: false) {} else { Issue.record("Old numbers look current") }
    }

    @Test func disconnectedDuetHasNoBank() throws {
        let duet = try Reading([], extras: .duet(end: nil, grants: [Grant(count: 1, end: Date() + 40 * 3600)]))
        let board = try board([.claude: .ready(try Reading([week(0.5)]), failure: nil), .duet: .ready(duet, failure: nil)])
        #expect(board.store.bank(for: .claude) != nil)
        board.store.included = { $0 == .claude }
        #expect(board.tools.map(\.service) == [.claude] && board.tools[0].bank == nil)
    }

    @Test func damagedHistoryKeepsTheRest() throws {
        let file = temporary(), copy = file.deletingLastPathComponent().appending(path: "saved.damaged.json")
        var row = ToolRow(id: "Claude", service: .claude, name: "Claude")
        row.long = try week(0.5)
        History(file: file).record([row], now: Date() - 86400)
        #expect(!FileManager.default.fileExists(atPath: copy.path))
        var json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        json["Muse"] = ["window": 5]
        try JSONSerialization.data(withJSONObject: json).write(to: file)
        let again = History(file: file)
        #expect(again.all("Claude").count == 1 && FileManager.default.fileExists(atPath: copy.path))
        again.record([row], now: Date())
        #expect(History(file: file).all("Claude").count == 2)
        try Data("nonsense".utf8).write(to: file)
        #expect(History(file: file).all("Claude").isEmpty)
        #expect(try String(contentsOf: copy, encoding: .utf8) == "nonsense")
    }

    @Test func damagedStatusKeepsTheRest() throws {
        let file = temporary()
        var status = Status()
        status.account = 2
        status.services["Claude"] = .ready(try Reading([week(0.5)]), failure: nil)
        status.services["Muse"] = .failed(.web)
        try status.save(file)
        try String(contentsOf: file, encoding: .utf8).replacing("\"web\"", with: "\"newkind\"").write(to: file, atomically: true, encoding: .utf8)
        let loaded = Status.load(file)
        #expect(Array(loaded.services.keys) == ["Claude"] && loaded.account == 2)
    }

    @Test func handDates() throws {
        func day(_ month: Int, _ day: Int, _ year: Int = 2027) -> Date {
            Calendar.current.date(from: DateComponents(year: year, month: month, day: day, hour: 9))!
        }
        // The 31st comes back after a short month.
        for (now, next) in [(day(2, 10), day(2, 28)), (day(3, 5), day(3, 31)), (day(4, 2), day(4, 30))] {
            let tool = HandTool(name: "Suno", period: .month, left: 0.5, setAt: day(1, 1), resetsAt: day(1, 31))
            #expect(HandDraft(tool, now: now).reset == next)
        }
        // A form left open past its own reset, then a typing mistake in the year
        var draft = HandDraft(name: "Suno", tool: nil, now: day(2, 10))
        draft.period = .hours
        draft.left = "80"
        #expect(draft.tool(at: day(2, 10)) != nil)
        #expect(draft.tool(at: day(2, 11)) == nil && draft.problem(at: day(2, 11)) == "The next reset has to be in the future")
        draft.reset = day(1, 1, 2127)
        #expect(draft.tool(at: day(2, 10)) == nil && draft.problem == "Check the year of the next reset")
    }
}
