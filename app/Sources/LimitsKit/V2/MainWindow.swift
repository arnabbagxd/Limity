import AppKit
import SwiftUI

/// The Overview page: every tool in one list.
struct MainWindow: View {
    @Bindable private var dashboard: Dashboard
    private let navigator: Navigator, onSignIn: (Service) -> Void
    /// Keyboard focus on the row that adds a tool
    private static let add = "add"

    @State private var hovered: String?
    @State private var heights: [String: CGFloat] = [:]
    @State private var drag: WindowReorder?
    /// The dropped row on its way into place
    @State private var landing: (id: String, offset: CGFloat)?
    /// Escape was pressed, so the rest of this drag does nothing
    @State private var escaped = false
    @State private var escapeMonitor: Any?
    @State private var toast: Toast?
    @State private var showsFocus = false
    @State private var scrolled = false
    @GestureState private var pressing = false
    @FocusState private var focused: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    private struct Toast { let id = UUID(); let text: String; let undo: () -> Void }

    init(dashboard: Dashboard, navigator: Navigator = Navigator(), onSignIn: ((Service) -> Void)? = nil) {
        self.dashboard = dashboard; self.navigator = navigator
        self.onSignIn = onSignIn ?? { dashboard.store.signIn($0) }
    }

    private var motion: Animation? { reduceMotion ? nil : .snappy(duration: 0.22) }

    /// The list stays still while a row is being dragged, even if new readings arrive.
    private var items: [ListItem] {
        let current = dashboard.items
        guard let drag else { return current }
        let kept = drag.ids.compactMap { id in current.first { $0.id == id } }
        return kept.count == current.count ? kept : current
    }

    var body: some View {
        let items = items, count = items.count
        GeometryReader { proxy in
            let columns = columns(proxy.size.width, compact: count > 8)
            VStack(spacing: 0) {
                WindowToolbar(dashboard: dashboard, animation: motion,
                              // Not the list's own columns, so the filter stays put while it is used
                              column: 24 + WindowColumns(width: proxy.size.width, compact: false, filter: .all).tool)
                if dashboard.tools.isEmpty, dashboard.prefs.byHand.isEmpty { noTools } else if count == 0 { noLimit } else {
                    list(items, columns, proxy.size.width)
                }
            }
        }
        .background(Theme.window)
        .overlay(alignment: .bottom) { toastView }
        .ignoresSafeArea(edges: .top)
        .frame(idealWidth: 800, idealHeight: idealHeight(count))
    }

    /// The smallest window has room for one line a tool.
    private func columns(_ width: CGFloat, compact: Bool) -> WindowColumns {
        WindowColumns(width: width, compact: compact || width < 640, filter: dashboard.filter)
    }

    private func idealHeight(_ count: Int) -> CGFloat {
        let list = count > 8 ? CGFloat(count) * 40 : CGFloat(max(count, 2)) * 72
        return min(860, 174 + (dashboard.tools.isEmpty ? 0 : ActivityStrip.height) + list + 44 + 40 + (dashboard.open == nil ? 0 : 169))
    }

    /// Sample data is never checked, so it is never offline.
    private var online: Bool { dashboard.isDemo || dashboard.store.online }

    // MARK: Above the list

    private func headings(_ columns: WindowColumns, _ rows: [ToolRow]) -> some View {
        HStack(spacing: 0) {
            Text("Tool").frame(width: columns.tool, alignment: .leading)
            if columns.showsShort { Text(shortHeading(rows)).frame(width: columns.short, alignment: .leading) }
            if columns.showsLong { Text("Left this week").frame(width: columns.long, alignment: .leading) }
            Text("Will it last?")
            Spacer(minLength: 0)
        }
        .font(Theme.meta).foregroundStyle(Theme.muted).lineLimit(1)
        .padding(.horizontal, 24).frame(height: 28)
        .accessibilityHidden(true)
    }

    private func shortHeading(_ rows: [ToolRow]) -> String {
        switch dashboard.filter {
        case .daily: "Daily limit"
        case .hourly: rows.allSatisfy { $0.short?.name == "5 hours" } ? "5-hour limit" : "Hourly limit"
        default: "Left now"
        }
    }

    // MARK: List

    private func list(_ items: [ListItem], _ columns: WindowColumns, _ width: CGFloat) -> some View {
        ScrollViewReader { scroller in
            ScrollView {
                VStack(spacing: 0) {
                    WindowHeader(dashboard: dashboard).scrollMark($scrolled)
                    if let activity = dashboard.activity() {
                        ActivityStrip(activity: activity, side: .tools, width: width)
                            .overlay(alignment: .bottom) { Hairline() }.zIndex(2)
                    }
                    headings(columns, dashboard.rows)
                    ForEach(items) { item($0, items, columns) }
                    addRow(items)
                    footer
                }.coordinateSpace(.named("rows"))
            }
            .scrollBounceBehavior(.basedOnSize).modifier(ScrollEdge(scrolled: $scrolled))
            .onChange(of: focused) { _, id in
                showsFocus = NSApp?.currentEvent?.type == .keyDown
                if showsFocus, let id { scroller.scrollTo(id) }
            }
            .onChange(of: pressing) { _, down in if !down { endDrag() } }
            .onDisappear(perform: endDrag)
        }
    }

    @ViewBuilder private func item(_ item: ListItem, _ items: [ListItem], _ columns: WindowColumns) -> some View {
        switch item {
        case .read(let row):
            placed(read(row, items, columns), item, items) { Button(hideLabel(row)) { hide(row) } }
        case .hand(let tool):
            placed(hand(tool, items, columns), item, items) {
                Button("Update") { update(tool) }
                if let link = tool.link { Button("Open usage page") { openURL(link) } }
            }
        }
    }

    private func hand(_ tool: HandTool, _ items: [ListItem], _ columns: WindowColumns) -> some View {
        let index = items.firstIndex { $0.id == tool.id } ?? 0
        return HandRow(tool: tool, columns: columns, now: dashboard.now, average: dashboard.average) { update(tool) }
            .onTapGesture { focused = tool.id }
            .accessibilityActions {
                if index > 0 { Button("Move up") { step(.hand(tool), -1) } }
                if index < items.count - 1 { Button("Move down") { step(.hand(tool), 1) } }
            }
    }

    private func read(_ row: ToolRow, _ items: [ListItem], _ columns: WindowColumns) -> some View {
        let now = dashboard.now, open = dashboard.open == row.id, lifted = drag?.id == row.id
        let index = items.firstIndex { $0.id == row.id } ?? 0
        let action = WindowNote(row, filter: columns.filter, now: now, online: online).action
        return VStack(spacing: 0) {
            WindowRow(row: row, columns: columns, now: now, open: open, hovering: lifted || (drag == nil && hovered == row.id),
                      busy: dashboard.store.jobs[row.service] != nil, online: online, act: { act($0, row) })
                .onTapGesture { focused = row.id; toggle(row) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(WindowRow.sentence(row, columns: columns, now: now, online: online))
                .accessibilityAddTraits(.isButton)
                .accessibilityHint(row.forecasted == nil ? "" : open ? "Closes the forecast" : "Opens the forecast")
                .accessibilityAction { if row.forecasted == nil, let action { act(action, row) } else { toggle(row) } }
                .accessibilityActions {
                    if let action { Button(action.rawValue) { act(action, row) } }
                    if index > 0 { Button("Move up") { step(.read(row), -1) } }
                    if index < items.count - 1 { Button("Move down") { step(.read(row), 1) } }
                    Button(hideLabel(row)) { hide(row) }
                }
            if open, row.forecasted != nil {
                WindowForecast(row: row, now: now, named: dashboard.filter == .hourly || dashboard.filter == .daily)
                    .transition(.opacity)
            }
        }
    }

    /// What every row can do: hover, focus, keys, its menu and being dragged.
    private func placed(_ content: some View, _ row: ListItem, _ items: [ListItem], @ViewBuilder menu: () -> some View) -> some View {
        let open = dashboard.open == row.id, lifted = drag?.id == row.id
        let index = items.firstIndex { $0.id == row.id } ?? 0
        return content
        .background(open || lifted ? Theme.raised : hovered == row.id && drag == nil ? Theme.raised.opacity(0.5) : Theme.window)
        .overlay(alignment: .top) { Theme.hairline.frame(height: 1).opacity(lifted ? 0 : 1) }
        .overlay {
            if showsFocus, focused == row.id { focusRing }
        }
        .clipped()
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[row.id] = $0 }
        .shadow(color: .black.opacity(lifted ? 0.28 : 0), radius: lifted ? 12 : 0, y: lifted ? 4 : 0)
        .onHover { inside in if inside { hovered = row.id } else if hovered == row.id { hovered = nil } }
        .contextMenu {
            Button("Move up") { step(row, -1) }.disabled(index == 0)
            Button("Move down") { step(row, 1) }.disabled(index == items.count - 1)
            Divider()
            menu()
        }
        .focusable().focusEffectDisabled().focused($focused, equals: row.id)
        .onKeyPress(keys: [.upArrow, .downArrow, .space, .return]) { press(row, items, $0) }
        .gesture(dragging(row, items))
        .offset(y: drag?.offset(of: row.id) ?? (landing?.id == row.id ? landing!.offset : 0))
        .zIndex(lifted || landing?.id == row.id ? 1 : 0)
        .id(row.id)
    }

    private func addRow(_ items: [ListItem]) -> some View {
        Button { navigator.go(.connect) } label: {
            HStack(spacing: 10) {
                WindowIcon(kind: .plus).frame(width: 20)
                Text("Add a tool").font(Theme.body)
                Spacer(minLength: 0)
            }
            .foregroundStyle(hovered == Self.add ? Theme.primary : Theme.secondary)
            .padding(.horizontal, 24).frame(height: 44)
            .background(Theme.raised.opacity(hovered == Self.add ? 0.5 : 0))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .top) { Hairline() }
        .overlay { if showsFocus, focused == Self.add { focusRing } }
        .onHover { inside in if inside { hovered = Self.add } else if hovered == Self.add { hovered = nil } }
        .focusable().focusEffectDisabled().focused($focused, equals: Self.add)
        .onKeyPress(keys: [.upArrow, .space, .return]) { press in
            showsFocus = true
            if press.key != .upArrow { navigator.go(.connect) } else if let last = items.last { focused = last.id }
            return .handled
        }
        .id(Self.add)
    }

    private var focusRing: some View {
        RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.secondary, lineWidth: 2).padding(3).allowsHitTesting(false)
    }

    private var footer: some View {
        TimelineView(.everyMinute) { _ in
            Text(footerText).font(Theme.meta).foregroundStyle(Theme.muted).lineLimit(2)
                .padding(.horizontal, 24).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
        }
    }

    private var footerText: String {
        if dashboard.filter != .all {
            let shown = Set(dashboard.rows.map(\.id))
            // A tool that couldn't be read may well have the limit, so it isn't named.
            let without = dashboard.tools.filter { !shown.contains($0.id) && ($0.short != nil || $0.long != nil) }.map(\.name)
            if !without.isEmpty {
                let others = without.count == dashboard.tools.count - shown.count && dashboard.byHand.count == dashboard.prefs.byHand.count
                return WindowWords.missing(dashboard.filter, without, others: others)
            }
        }
        let outdated = dashboard.tools.filter { PopoverText(row: $0, now: dashboard.now).outdated }.count
        if let note = WindowWords.outdated(outdated) { return note }
        let latest = dashboard.isDemo ? nil : dashboard.store.status.services.values.compactMap(\.reading?.observedAt).max()
        return (dashboard.filter == .weekly ? WindowWords.sorted(dashboard.prefs.sort) + ". " : "")
            + (dashboard.isDemo ? "Percentages show what’s left. Sample data" : "Percentages show what’s left") + leavesOut + (latest.map { ". " + WindowWords.updated($0, now: .now) } ?? "")
    }

    /// Said once, for the tools the average can't count
    private var leavesOut: String {
        let names = dashboard.byHand.map(\.name)
        guard dashboard.average != nil, !names.isEmpty else { return "" }
        return ". The average leaves out " + (names.count == 1 ? names[0] + ", because you type it in"
            : names.count == 2 ? Words.list(names) + ", because you type them in" : "the \(names.count) tools you type in")
    }

    // MARK: Nothing to list

    private var noLimit: some View {
        let checking = !dashboard.tools.isEmpty && dashboard.tools.allSatisfy { $0.state == .checking }
        return empty(checking ? "Checking your tools" : "No tool has \(dashboard.filter == .hourly ? "an" : "a") \(dashboard.filter.rawValue.lowercased()) limit",
                     checking ? nil : "Show all limits") { dashboard.filter = .all }
    }

    private var noTools: some View {
        let hidden = !dashboard.prefs.hidden.isEmpty
        return empty(hidden ? "All your tools are hidden" : "See what’s left on all your AI tools",
                     detail: hidden ? nil : "\(appName) shows what’s left in your menu bar", mood: .curious, hidden ? "Show all tools" : "Connect a tool") {
            if hidden { dashboard.prefs.hidden = [] } else { navigator.go(.connect) }
        }
    }

    private func empty(_ text: String, detail: String? = nil, mood: CatMood = .asleep, _ button: String?, _ action: @escaping () -> Void) -> some View {
        VStack(spacing: 12) {
            CatFace(mood: mood, color: dashboard.prefs.catColor, size: 64)
            VStack(spacing: 4) {
                Text(text).font(Theme.heading).foregroundStyle(Theme.primary)
                if let detail { Text(detail).font(Theme.body).foregroundStyle(Theme.secondary) }
            }
            if let button {
                Button(action: action) {
                    Text(button).font(Theme.bodyMedium).foregroundStyle(Theme.primary).padding(.horizontal, 12).frame(height: 28)
                        .background(Theme.control, in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 52)
    }

    // MARK: Actions

    private func toggle(_ row: ToolRow) {
        guard row.forecasted != nil else { return }
        withAnimation(motion) { dashboard.open = dashboard.open == row.id ? nil : row.id }
    }

    private func update(_ tool: HandTool) { navigator.go(.addTool(tool.id)) }

    private func act(_ action: WindowNote.Action, _ row: ToolRow) {
        switch action {
        case .signIn: onSignIn(row.service)
        case .retry: if !dashboard.isDemo { dashboard.store.retry(row.service) }
        }
    }

    private func hideLabel(_ row: ToolRow) -> String { row.name == row.service.short ? "Hide" : "Hide " + row.service.short }

    private func hide(_ row: ToolRow) {
        let key = row.service.rawValue, prefs = dashboard.prefs
        withAnimation(motion) { _ = prefs.hidden.insert(key) }
        show(Toast(text: row.service.short + " is hidden") { prefs.hidden.remove(key) })
    }

    private func press(_ row: ListItem, _ items: [ListItem], _ key: KeyPress) -> KeyPress.Result {
        showsFocus = true
        guard key.key == .upArrow || key.key == .downArrow else {
            switch row { case .read(let row): toggle(row); case .hand(let tool): update(tool) }
            return .handled
        }
        let distance = key.key == .upArrow ? -1 : 1
        if key.modifiers.contains(.option) { step(row, distance); return .handled }
        if distance == 1, row.id == items.last?.id { focused = Self.add; return .handled }
        guard let index = items.firstIndex(where: { $0.id == row.id }), items.indices.contains(index + distance) else { return .ignored }
        focused = items[index + distance].id
        return .handled
    }

    private func step(_ row: ListItem, _ distance: Int) {
        let ids = dashboard.items.map(\.id)
        guard drag == nil, let index = ids.firstIndex(of: row.id), ids.indices.contains(index + distance) else { return }
        withAnimation(motion) { move(row.id, to: index + distance) }
        AccessibilityNotification.Announcement("\(row.name), \(index + distance + 1) of \(ids.count)").post()
    }

    private func move(_ id: String, to index: Int) {
        let prefs = dashboard.prefs, sort = prefs.sort, order = prefs.order
        dashboard.move(id, to: index)
        guard sort != .mine, prefs.sort == .mine else { return }
        show(Toast(text: "Now in your own order") { prefs.sort = sort; prefs.order = order })
    }

    // MARK: Dragging

    private func dragging(_ row: ListItem, _ items: [ListItem]) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named("rows"))
            .updating($pressing) { _, state, _ in state = true }
            .onChanged { value in
                guard !escaped else { return }
                if drag == nil {
                    guard let start = WindowReorder(row.id, ids: items.map(\.id), heights: heights) else { return }
                    watchEscape()
                    withAnimation(motion) { drag = start }
                }
                guard let next = drag?.dragged(by: value.translation.height) else { return }
                if next.target != drag?.target { withAnimation(motion) { drag?.target = next.target } }
                drag?.translation = next.translation
            }
            .onEnded { _ in drop() }
    }

    private func drop() {
        guard let drag else { return }
        // First swap the order with every row staying where it is on screen, then let the dropped row settle.
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) {
            if drag.target != drag.from, dashboard.items.count == drag.ids.count { move(drag.id, to: drag.target) }
            landing = (drag.id, drag.remaining)
            self.drag = nil
        }
        Task { withAnimation(motion) { landing = nil } }
    }

    private func watchEscape() {
        guard escapeMonitor == nil else { return }
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53 else { return event }
            escaped = true
            withAnimation(motion) { drag = nil }
            return nil
        }
    }

    private func endDrag() {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
        escaped = false
        if drag != nil { withAnimation(motion) { drag = nil } }
    }

    // MARK: Toast

    private func show(_ next: Toast) {
        withAnimation(motion) { toast = next }
        AccessibilityNotification.Announcement(next.text).post()
    }

    @ViewBuilder private var toastView: some View {
        if let toast {
            HStack(spacing: 12) {
                Text(toast.text).font(Theme.body).foregroundStyle(Theme.primary)
                Button { withAnimation(motion) { toast.undo(); self.toast = nil } } label: {
                    Text("Undo").font(Theme.metaMedium).foregroundStyle(Theme.primary).padding(.horizontal, 10).frame(height: 24)
                        .background(Theme.control, in: RoundedRectangle(cornerRadius: 6))
                }.buttonStyle(.plain)
            }
            .padding(.leading, 14).padding(.trailing, 6).frame(height: 36)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.lineStrong) }
            .shadow(color: .black.opacity(0.2), radius: 8, y: 2)
            .padding(.bottom, 16)
            .transition(.opacity)
            .task(id: toast.id) {
                try? await Task.sleep(for: .seconds(6))
                if !Task.isCancelled { withAnimation(motion) { self.toast = nil } }
            }
        }
    }
}
