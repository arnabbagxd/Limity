import Foundation
import Observation

/// One line of the lists: a tool the app reads, or one typed in by hand.
enum ListItem: Identifiable {
    case read(ToolRow), hand(HandTool)
    var id: String { switch self { case .read(let row): row.id; case .hand(let tool): tool.id } }
    var name: String { switch self { case .read(let row): row.name; case .hand(let tool): tool.name } }
}

/// The one object every view reads. Live data comes from Store, demo data is fixed.
@MainActor @Observable final class Dashboard {
    let store: Store
    let prefs: Prefs
    @ObservationIgnored let history: History
    @ObservationIgnored private let demo: [ToolRow]?
    var isDemo: Bool { demo != nil }
    var filter: LimitFilter = .all
    /// Runs after a tool typed in by hand is saved
    @ObservationIgnored var saved: () -> Void = {}
    /// The row whose forecast is open in the main window
    var open: String?

    init(store: Store, prefs: Prefs, history: History, demo: [ToolRow]? = nil) {
        self.store = store; self.prefs = prefs; self.history = history; self.demo = demo
    }

    var now: Date { store.now }

    private var everything: [ToolRow] { demo ?? Service.allCases.filter(store.included).flatMap(live) }

    /// Every visible tool, unsorted and unfiltered.
    var tools: [ToolRow] { everything.filter { !prefs.hidden.contains($0.service.rawValue) } }

    /// Tools with something to show first, sorted the way the person chose. Tools without a reading go last.
    var rows: [ToolRow] { sorted(tools.filter { $0.matches(filter) }) }

    /// `rows` and the tools typed in by hand. Those come last, except where "My order" puts them.
    var items: [ListItem] {
        let all = rows.map(ListItem.read) + byHand.map(ListItem.hand)
        guard prefs.sort == .mine else { return all }
        let places = Dictionary(prefs.order.enumerated().map { ($1, $0) }) { first, _ in first }
        return all.enumerated().map { (places[$1.id] ?? .max, $0, $1) }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map(\.2)
    }

    func sorted(_ list: [ToolRow]) -> [ToolRow] { sorted(list, filter) }

    private func sorted(_ list: [ToolRow], _ filter: LimitFilter) -> [ToolRow] {
        let now = now, far = Double.greatestFiniteMagnitude
        func key(_ row: ToolRow) -> (Double, Double, String, String) {
            func place(_ value: Double) -> (Double, Double, String, String) {
                let last = prefs.sort != .mine && row.window(filter, now) == nil
                return (last ? 1 : 0, value, row.name, row.id)
            }
            switch prefs.sort {
            case .least: return place(row.window(filter, now)?.remaining.share ?? far)
            case .soonest:
                if !row.empty(filter, now).isEmpty { return place(0) }
                switch row.outlook(filter, now) {
                case .usedUp: return place(0)
                case .runsOut(let range, _): return place(range.lowerBound.timeIntervalSince1970)
                default: return place(far)
                }
            case .reset:
                let window = filter == .all ? row.window(.weekly, now) ?? row.window(.all, now) : row.window(filter, now)
                return place(window?.resetsAt?.timeIntervalSince1970 ?? far)
            case .name: return place(0)
            case .mine: return place(prefs.order.firstIndex(of: row.id).map(Double.init) ?? far)
            }
        }
        return list.map { (key($0), $0) }.sorted { $0.0 < $1.0 }.map(\.1)
    }

    /// Moves a visible row and switches to "My order". `index` is where the row ends up in `items`.
    /// Hidden and filtered tools keep their places, and so do saved ones that have no row right now.
    func move(_ id: String, to index: Int) {
        let visible = items.map(\.id)
        guard let from = visible.firstIndex(of: id), visible.indices.contains(index), from != index else { return }
        var next = visible
        next.remove(at: from); next.insert(id, at: index)
        let present = sorted(everything, .all).map(\.id) + prefs.byHand.map(\.id)
        var full = prefs.sort == .mine
            ? prefs.order + present.filter { !prefs.order.contains($0) }
            : present + prefs.order.filter { !present.contains($0) }
        let slots = full.indices.filter { visible.contains(full[$0]) }
        for (slot, value) in zip(slots, next) { full[slot] = value }
        prefs.order = full
        prefs.sort = .mine
    }

    /// Keeps today's readings for the estimates. Call after each refresh.
    func recordHistory() {
        guard !isDemo else { return }
        history.record(everything, now: now)
    }

    // MARK: Menu bar

    /// The single number beside the cat. Nil until something has been read.
    var share: Double? {
        let tools = tools
        // A tool that needs signing in again still has its old reading, which must not count.
        let ready = tools.filter { $0.counts && $0.left(now) != nil }
        switch prefs.mode {
        case .average:
            // One kind of limit only, so a fresh 5-hour window can't hide an empty week.
            let all = ready.compactMap { ($0.window(.weekly, now) ?? $0.tightest(now))?.remaining.share }
            return all.isEmpty ? nil : all.reduce(0, +) / Double(all.count)
        case .lowest: return ready.compactMap { $0.left(now) }.min()
        case .one:
            // Never show another tool's number in place of a chosen one that can't be read.
            return oneTool.flatMap { $0.counts ? $0.left(now) : nil }
        }
    }
    var menuText: String { share.map { "\(Int(($0 * 100).rounded()))%" } ?? "–" }

    // MARK: Words

    var headline: String { handOnly?.0 ?? Words.headline(tools, filter: filter, now: now) }
    var subline: String { handOnly?.1 ?? Words.subline(tools, filter: filter, now: now) }
    var popoverHeadline: String { handOnly?.0 ?? Words.popoverHeadline(tools, filter: filter, now: now) }
    var popoverSubline: String { handOnly?.1 ?? Words.popoverSubline(tools, filter: filter, now: now) }
    /// Both lines of the "Will it last?" column for the limit the filter is about
    func outlookText(_ row: ToolRow) -> (String, String?) { Words.outlook(row, filter: filter, now: now) }

    // MARK: Live rows

    private func live(_ service: Service) -> [ToolRow] {
        let state = store.menuState(service)
        let lines: [Line]
        if service == .duet, let reading = state.reading, case .shared = Allowance(reading, now: now) { lines = [Line(service: service)] }
        else { lines = Line.make(service, state.reading?.windows ?? []) }
        return lines.map { line in
            // Only Antigravity has pools. Elsewhere `pool` is a short limit's name, which would change the id from one reading to the next.
            let pool = service == .antigravity && line.main?.short == false ? line.pool : nil
            let windows = ([line.main].compactMap { $0 } + line.others).map { window in
                guard pool != nil else { return window }
                let label = line.label(window)
                return (try? Window(label == "weekly" ? "Weekly" : label, window.remaining, window.resetsAt)) ?? window
            }
            let long = windows.first { !$0.brief }
            let short = windows.first { $0.brief }
            var row = ToolRow(id: service.rawValue + (pool ?? ""), service: service, name: service.short + (pool.map { ", " + $0 } ?? ""))
            row.short = short; row.long = long
            row.others = windows.filter { w in w.name != short?.name && w.name != long?.name }
            row.note = switch service {
            case .codex: "Codex limits"
            case .duet: line.main == nil && state.reading != nil ? "Uses your Claude limits" : "Extra credit"
            default: nil
            }
            row.bank = store.bank(for: service)
            row.state = rowState(service, state)
            if let window = long ?? short {
                let past = history.current(row.id, window: window)
                row.samples = past.samples
                row.outlook = Forecast.outlook(window, samples: past.samples, state: row.state, now: now, began: past.began)
            } else { row.outlook = Forecast.outlook(nil, samples: [], state: row.state, now: now) }
            return row
        }
    }

    private func rowState(_ service: Service, _ state: ServiceState) -> RowState {
        switch state {
        case .loading: store.online ? .checking : .offline
        // Nothing is checked without a connection, so after a missed check the numbers are old.
        case .ready(let reading, nil) where !store.online && !reading.windows.isEmpty && now.timeIntervalSince(reading.observedAt) > 600:
            .stale(.web, since: reading.observedAt)
        case .ready(_, nil): .ok
        case .ready(let reading, let issue?): .stale(issue, since: reading.observedAt)
        case .needsSignIn: .needsSignIn
        case .toolNotInstalled: .notInstalled
        case .notAvailable(let why): .unavailable(why)
        case .failed(let issue): .failed(issue)
        }
    }
}
