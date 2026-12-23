import SwiftUI

/// One line of the sidebar, and where it goes.
struct SidebarItem: Identifiable, Equatable {
    enum Mark: Equatable { case icon(WindowIcon.Kind), service(Service), hand(HandTool) }
    let screen: Screen
    let name: String
    let mark: Mark
    /// 0 to 1. Nil when there is no number to trust.
    var share: Double?
    /// Pages without a number show none, tools without one show a dash.
    var counted = true
    /// Said after the name
    var spoken = ""

    var id: Screen { screen }
    var number: String { share.map(WindowWords.percent) ?? (counted ? "–" : "") }
    var low: Bool { share.map { $0 <= 0.2 } ?? false }
    var sentence: String { spoken.isEmpty ? name : name + ", " + spoken }

    static let connect = SidebarItem(screen: .connect, name: "Connect tools", mark: .icon(.plus), counted: false)
    static let settings = SidebarItem(screen: .settings, name: "Settings", mark: .icon(.settings), counted: false)
}

@MainActor extension Dashboard {
    /// The longest limit of one tool, the same number the average is made of
    func weekly(_ row: ToolRow) -> Double? {
        row.counts ? (row.window(.weekly, now) ?? row.tightest(now))?.remaining.share : nil
    }

    var sidebarOverview: SidebarItem {
        // Always the average, even when the menu bar shows one tool.
        let all = tools.compactMap(weekly), share = all.isEmpty ? nil : all.reduce(0, +) / Double(all.count)
        return SidebarItem(screen: .overview, name: "Overview", mark: .icon(.gauge), share: share, counted: false,
                           spoken: share.map { WindowWords.percent($0) + " left across your tools" } ?? "")
    }

    /// Always in the same place, whatever the list on the right is sorted by. Tools typed in by hand come last.
    var sidebarTools: [SidebarItem] {
        let order: [Service] = [.claude, .codex, .gemini, .duet, .grok, .muse, .antigravity]
        let read = order.flatMap { service in tools.filter { $0.service == service } }.map { row in
            let share = weekly(row)
            return SidebarItem(screen: .tool(row.id), name: row.name, mark: .service(row.service), share: share,
                               spoken: share.map { WindowWords.percent($0) + " left" } ?? "no number")
        }
        return read + prefs.byHand.map { tool in
            let share = tool.window(now)?.remaining.share
            return SidebarItem(screen: .tool(tool.id), name: tool.name, mark: .hand(tool), share: share,
                               spoken: "entered by you, " + (share.map { WindowWords.percent($0) + " left" } ?? "needs updating"))
        }
    }

    /// False for a page about a tool that is gone or hidden
    func has(_ screen: Screen) -> Bool {
        switch screen {
        case .tool(let id): row(id) != nil || prefs.byHand.contains { $0.id == id }
        case .addTool(let id?): prefs.byHand.contains { $0.id == id }
        default: true
        }
    }
}

/// Every place in the window. Up and down move through it, like the sidebar in Finder.
struct Sidebar: View {
    static let width: CGFloat = 208
    let dashboard: Dashboard
    let navigator: Navigator
    @FocusState private var focused: Bool
    @State private var showsFocus = false

    /// The form belongs to the tool it changes, or to Connect tools for a new one.
    private var selected: Screen {
        switch navigator.screen {
        case .addTool(let id): id.map(Screen.tool) ?? .connect
        case .track: .connect
        case .tool(let id): .tool(dashboard.row(id)?.id ?? id)
        case let screen: screen
        }
    }

    var body: some View {
        let tools = dashboard.sidebarTools
        VStack(alignment: .leading, spacing: 2) {
            brand
            row(dashboard.sidebarOverview)
            if tools.isEmpty { Spacer(minLength: 0) } else {
                Text("Your tools").font(Theme.meta).foregroundStyle(Theme.muted)
                    .padding(EdgeInsets(top: 16, leading: 8, bottom: 6, trailing: 8)).frame(height: 38)
                    .accessibilityAddTraits(.isHeader)
                ScrollViewReader { scroller in
                    ScrollView {
                        VStack(spacing: 2) { ForEach(tools) { row($0) } }
                    }
                    .scrollBounceBehavior(.basedOnSize).scrollIndicators(.never)
                    .onChange(of: selected, initial: true) { _, screen in scroller.scrollTo(screen) }
                }
            }
            row(.connect)
            row(.settings)
        }
        .padding(.horizontal, 12).padding(.bottom, 12)
        .frame(width: Self.width).frame(maxHeight: .infinity, alignment: .top)
        .background { WindowDragArea() }
        .background(Theme.raised)
        .focusable().focusEffectDisabled().focused($focused)
        .onKeyPress(keys: [.upArrow, .downArrow]) { press in
            showsFocus = true
            step(press.key == .upArrow ? -1 : 1)
            return .handled
        }
        .onChange(of: focused) { _, now in showsFocus = now && NSApp?.currentEvent?.type == .keyDown }
        .accessibilityElement(children: .contain).accessibilityLabel("Sidebar")
    }

    private var brand: some View {
        HStack(spacing: 6) {
            CatView(share: 1).frame(width: 24, height: 20).offset(y: -1) // level with the capital L
            Text(appName).font(Theme.bodyMedium).foregroundStyle(Theme.primary)
            Spacer(minLength: 0)
            if dashboard.isDemo { Text("Sample data").font(Theme.meta).foregroundStyle(Theme.muted) }
        }
        .lineLimit(1).padding(.horizontal, 8)
        // The window buttons sit in the first 52 points.
        .padding(.top, 58).padding(.bottom, 16)
        .allowsHitTesting(false).accessibilityElement(children: .combine)
    }

    private func row(_ item: SidebarItem) -> some View {
        SidebarRow(item: item, selected: selected == item.screen, ring: showsFocus && focused && selected == item.screen) {
            focused = true
            navigator.go(item.screen)
        }.id(item.screen)
    }

    private func step(_ distance: Int) {
        let all = ([dashboard.sidebarOverview] + dashboard.sidebarTools + [.connect, .settings]).map(\.screen)
        guard let index = all.firstIndex(of: selected) else { navigator.go(.overview); return }
        if all.indices.contains(index + distance) { navigator.go(all[index + distance]) }
    }
}

private struct SidebarRow: View {
    let item: SidebarItem
    let selected: Bool, ring: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                mark.frame(width: 16, height: 16)
                Text(item.name).font(selected ? Theme.bodyMedium : Theme.body).foregroundStyle(selected ? Theme.primary : Theme.secondary)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
                Text(item.number).font(Theme.meta).monospacedDigit().foregroundStyle(item.low ? Theme.lowText : Theme.secondary)
                    .fixedSize()
            }
            .lineLimit(1).padding(.horizontal, 8).frame(height: 32)
            .background(Theme.control.opacity(selected ? 1 : hovering ? 0.5 : 0), in: RoundedRectangle(cornerRadius: 8))
            .overlay { if ring { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.secondary, lineWidth: 2) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusable(false).onHover { hovering = $0 }.help(item.name)
        .accessibilityLabel(item.sentence).accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder private var mark: some View {
        switch item.mark {
        case .icon(let kind): WindowIcon(kind: kind).foregroundStyle(Theme.secondary)
        case .service(let service): ToolMark(service: service, size: 16)
        case .hand(let tool): LibraryMark(tool: tool.tool, name: tool.name, size: 16)
        }
    }
}
