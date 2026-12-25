import AppKit
import SwiftUI

/// The page of one tool: the answer, each limit, then the forecast and other facts.
struct ToolPage: View {
    let shell: ShellModel
    let id: String

    var body: some View {
        let dashboard = shell.dashboard
        if let row = Self.row(id, dashboard) { ToolPageRead(shell: shell, row: row) }
        else if let tool = dashboard.prefs.byHand.first(where: { $0.id == id }) { ToolPageHand(shell: shell, tool: tool).id(id) }
        else { ToolPageGone(shell: shell, account: Self.account(id)) }
    }

    /// Antigravity has one row per pool, but only a plain row while nothing has been read, so its id can change.
    static func row(_ id: String, _ dashboard: Dashboard) -> ToolRow? {
        dashboard.row(id)
    }

    /// "Claude Duet" also starts with "Claude", so only a service with pools may have more after its name.
    static func account(_ id: String) -> Account? {
        Account(rawValue: id) ?? (id.hasPrefix(Service.antigravity.rawValue) ? .antigravity : nil)
    }
}

/// A tool the app reads itself.
private struct ToolPageRead: View {
    let shell: ShellModel
    let row: ToolRow
    @State private var scrolled = false
    @State private var week = ModelUse.Week()
    private static let use = ModelUse()

    var body: some View { GeometryReader { page($0.size.width) }.task(id: row.service) { await readWeek() } }

    /// Reads this Mac's logs when the page opens and every 10 minutes after that.
    private func readWeek() async {
        week = .init()
        guard !shell.dashboard.isDemo, row.service == .claude || row.service == .codex else { return }
        let service = row.service
        while !Task.isCancelled {
            let work = Task(priority: .utility) { try await Self.use.week(service) }
            let found = try? await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
            guard !Task.isCancelled else { return }
            week = found ?? .init()
            try? await Task.sleep(for: .seconds(600))
        }
    }

    private func page(_ width: CGFloat) -> some View {
        let dashboard = shell.dashboard, store = dashboard.store, now = dashboard.now
        let week = dashboard.isDemo ? ToolPageActivity.sampleWeek(row.service) : week
        let reading = dashboard.isDemo ? nil : store.menuState(row.account).reading
        // Sample data has no reading, only the measurements.
        let text = ToolPageText(row, now: now, readAt: reading?.observedAt ?? row.samples.last?.at, online: dashboard.isDemo || store.online)
        return VStack(spacing: 0) {
            PageBar(title: row.name) {
                WindowIconButton(icon: .refresh, label: store.jobs.isEmpty ? "Check again" : "Checking") {
                    if !dashboard.isDemo { store.refreshNow() }
                }.disabled(!store.jobs.isEmpty)
            }
            .overlay(alignment: .leading) {
                if let note = row.note, text.title != note {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(row.name).font(Theme.heading).hidden()
                        Text(note).font(Theme.meta).foregroundStyle(Theme.muted)
                    }.lineLimit(1).padding(.leading, 24).allowsHitTesting(false)
                }
            }
            ScrollView {
                VStack(spacing: 0) {
                    ToolPageHeader(text: text) {
                        if let action = text.action {
                            let busy = store.jobs[row.account] != nil
                            Button(busy ? "Checking" : action.rawValue) { act(action) }
                                .buttonStyle(ShellButton(strong: true)).disabled(busy).fixedSize()
                                .accessibilityLabel(action == .signIn ? "Sign in to \(row.name)" : "Check \(row.name) again")
                        }
                    }.scrollMark($scrolled)
                    ToolPageActivity(dashboard: dashboard, row: row, models: week.models, width: width).zIndex(2)
                    ToolPageLimits(windows: [row.short, row.long].compactMap { $0 }, now: now, old: text.old,
                                   noShort: row.short == nil && row.long != nil)
                    forecast(text, now)
                    if row.counts { ToolPageFacts(facts: ToolPageText.facts(row, extras: reading?.extras, cost: week.cost, now: now)) }
                }
            }.scrollBounceBehavior(.basedOnSize).modifier(ScrollEdge(scrolled: $scrolled))
        }
    }

    @ViewBuilder private func forecast(_ text: ToolPageText, _ now: Date) -> some View {
        if let window = row.forecasted, !window.expired(now) {
            VStack(alignment: .leading, spacing: 16) {
                Text(ToolPageText.heading(window)).font(Theme.heading).foregroundStyle(Theme.primary).accessibilityAddTraits(.isHeader)
                if let chart = ToolPageChart(row, text: text, now: now) { chart }
                else { Text(text.action == .signIn ? ToolPageChart.signedOut : ToolPageChart.tooEarly).font(Theme.body).foregroundStyle(Theme.secondary) }
            }
            .padding(24).frame(maxWidth: .infinity, alignment: .leading)
            Hairline()
        }
    }

    private func act(_ action: WindowNote.Action) {
        let store = shell.dashboard.store
        guard !shell.dashboard.isDemo else { return }
        switch action {
        case .signIn: store.signIn(row.account)
        case .retry: store.retry(row.account)
        }
    }
}

/// The answer first, with at most one button beside it.
struct ToolPageHeader<Actions: View>: View {
    let text: ToolPageText
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(text.title).font(Theme.title).foregroundStyle(text.old != nil && text.action == nil ? Theme.secondary : Theme.primary)
                    .accessibilityAddTraits(.isHeader)
                if let line = text.line {
                    HStack(alignment: .top, spacing: 8) {
                        if text.warns { WindowIcon(kind: .warning).padding(.top, 1) }
                        Text(line).font(Theme.body)
                    }.foregroundStyle(text.warns ? Theme.lowText : Theme.secondary)
                }
            }
            .monospacedDigit().fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            actions
        }
        .padding(EdgeInsets(top: 8, leading: 24, bottom: 24, trailing: 24))
    }
}

/// One line for each limit, with the numbers in one column at the right.
struct ToolPageLimits: View {
    let windows: [Window]
    let now: Date
    var old: ToolPageText.Old?
    /// The tool has only a longer limit
    var noShort = false
    /// Said instead of the reset time
    var note: String?
    /// Said under the name of the limit
    var detail: String?

    var body: some View {
        VStack(spacing: 0) {
            if noShort {
                Hairline()
                line("Short limit") { Text("None").font(Theme.body).foregroundStyle(Theme.muted).frame(width: column, alignment: .leading) }
                    .accessibilityElement(children: .ignore).accessibilityLabel("No short limit")
            }
            ForEach(windows, id: \.name) { window in
                Hairline()
                line(ToolPageText.limit(window)) {
                    WindowLimit(window: window.tagged, tag: ToolPageText.tagged(window), column: column,
                                columns: WindowColumns(width: 800, compact: false, filter: .all), now: now, dimmed: old != nil, note: note)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([ToolPageText.spoken(window, now: now, note: note), old?.note(now) ?? detail].compactMap { $0 }.joined(separator: ", "))
            }
            Hairline()
        }
    }

    private func line(_ name: String, @ViewBuilder _ value: () -> some View) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(Theme.bodyMedium).foregroundStyle(Theme.primary)
                if let line = old?.note(now) ?? detail { Text(line).font(Theme.meta).foregroundStyle(Theme.secondary) }
            }.lineLimit(1)
            Spacer(minLength: 0)
            value()
        }.monospacedDigit().padding(.horizontal, 24).frame(height: 72)
    }

    /// Wide enough for most reset times, or as wide as the longest, as the longest reset time, such as "Resets Wed 30 Dec, 9:30 AM".
    private var column: CGFloat {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        return windows.map { ((note ?? Words.reset($0, now: now)) as NSString).size(withAttributes: [.font: font]).width.rounded(.up) + 2 }
            .reduce(120, max)
    }
}

/// The smaller facts, one on each line.
private struct ToolPageFacts: View {
    let facts: [ToolPageText.Fact]

    var body: some View {
        ForEach(facts, id: \.name) { fact in
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(fact.name).font(Theme.body).lineLimit(1)
                    if let detail = fact.detail { Text(detail).font(Theme.meta).lineLimit(2) }
                }.foregroundStyle(Theme.secondary)
                Spacer(minLength: 0)
                Text(fact.value).font(Theme.bodyMedium).foregroundStyle(Theme.primary).lineLimit(1).layoutPriority(1)
            }
            .monospacedDigit().padding(.horizontal, 24).padding(.vertical, fact.detail == nil ? 0 : 8)
            .frame(minHeight: fact.detail == nil ? 44 : 56)
            .accessibilityElement(children: .combine)
            Hairline()
        }
    }
}

/// The tool was hidden, disconnected or removed while its page was open.
private struct ToolPageGone: View {
    let shell: ShellModel
    let account: Account?

    var body: some View {
        let prefs = shell.dashboard.prefs
        let hidden = account.flatMap { prefs.hidden.contains($0.rawValue) ? $0 : nil }
        VStack(spacing: 0) {
            PageBar(title: account.map(prefs.name) ?? "Tool")
            VStack(spacing: 12) {
                VStack(spacing: 4) {
                    Text(hidden.map { prefs.name($0) + " is hidden" } ?? "This tool isn’t on your list").font(Theme.heading).foregroundStyle(Theme.primary)
                        .accessibilityAddTraits(.isHeader)
                    Text(hidden == nil ? "It may have been removed or disconnected" : "It isn’t counted in the combined number")
                        .font(Theme.body).foregroundStyle(Theme.secondary)
                }.multilineTextAlignment(.center)
                if let hidden { Button("Show \(prefs.name(hidden))") { prefs.hidden.remove(hidden.rawValue) }.buttonStyle(ShellButton()) }
                else { Button("Back to overview") { shell.navigator.go(.overview) }.buttonStyle(ShellButton()) }
            }
            .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 52)
        }
    }
}
