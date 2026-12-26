import AppKit
import SwiftUI

struct PopoverView: View {
    nonisolated static let width: CGFloat = 320, rowHeight: CGFloat = 40, columnWidth: CGFloat = 52
    /// Eight tools, or seven and the suggestion, then the list scrolls
    nonisolated static let tallest: CGFloat = 500
    private static let headerHeight: CGFloat = 40, filterHeight: CGFloat = 32, columnsHeight: CGFloat = 20
    nonisolated static let tipHeight: CGFloat = 40
    private static let footerHeight: CGFloat = 40, listSpace = "popover list", refreshFocus = "refresh button", addFocus = "add a tool"

    @Bindable var dashboard: Dashboard
    private let maxHeight: CGFloat
    private let openWindow: () -> Void, openSettings: () -> Void, openConnect: () -> Void
    private let onSignIn: (Account) -> Void
    private let openTool: (String) -> Void

    /// Rows keep the order they had when the drag began, even if a new reading arrives.
    private struct Drag { let id: String; let order: [String]; var move: PopoverReorder }
    @State private var drag: Drag?
    /// Escape was pressed, so ignore the rest of this drag.
    @State private var cancelled = false
    @GestureState private var pressing = false
    @State private var escape: Any?
    @State private var hovered: String?
    /// A tool tracked by hand whose number is being changed
    @State private var updating: HandTool?
    @FocusState private var focused: String?
    /// The focus outline is only for people using the keyboard.
    @State private var keyboard = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    init(dashboard: Dashboard, maxHeight: CGFloat = PopoverView.tallest, openWindow: @escaping () -> Void = {},
         openSettings: @escaping () -> Void = {}, onSignIn: ((Account) -> Void)? = nil, openConnect: (() -> Void)? = nil,
         openTool: @escaping (String) -> Void = { _ in }) {
        self.openTool = openTool
        self.dashboard = dashboard
        self.maxHeight = maxHeight
        self.openWindow = openWindow
        self.openSettings = openSettings
        self.onSignIn = onSignIn ?? { dashboard.store.signIn($0) }
        self.openConnect = openConnect ?? openSettings
    }

    private var items: [ListItem] {
        let all = dashboard.items
        guard let drag else { return all }
        return drag.order.compactMap { id in all.first { $0.id == id } }
    }

    var body: some View {
        let items = items, rows = dashboard.rows, tools = dashboard.tools
        let connected = !tools.isEmpty || !dashboard.prefs.byHand.isEmpty
        VStack(spacing: 0) {
            if let updating {
                HandPopoverForm(tool: updating, now: dashboard.now, save: { dashboard.save($0); self.updating = nil },
                                cancel: { self.updating = nil })
            } else if connected {
                header
                PopoverFilter(filter: $dashboard.filter)
                    .padding(.horizontal, 12).frame(height: Self.filterHeight, alignment: .top)
                if let tip = dashboard.suggestion { suggestion(tip) }
                if items.isEmpty { noMatch }
                // Tools tracked by hand say which limit they mean, so they need no headings.
                else if rows.isEmpty { GlassLine() } else { columns }
                list(items)
            } else { empty }
            if updating == nil, connected { footer(sorting: connected, outdated: tools.filter { text($0).outdated }.count) }
        }
        .frame(width: Self.width)
        .fixedSize()
        .onChange(of: focused) { keyboard = NSApp.currentEvent?.type == .keyDown }
        .onChange(of: Set(items.map(\.id))) { endDrag() }
        .onChange(of: pressing) { _, down in if !down { endDrag() } }
        .onDisappear { endDrag() }
    }

    private func text(_ row: ToolRow) -> PopoverText {
        PopoverText(row: row, now: dashboard.now, filter: dashboard.filter)
    }

    private func animate(_ change: () -> Void) { withAnimation(reduceMotion ? nil : .snappy(duration: 0.2), change) }

    // MARK: Top

    private var header: some View {
        let checking = !dashboard.store.jobs.isEmpty
        return HStack(spacing: 8) {
            // Only the name: the rows already say what is low and what runs out.
            Text(appName).font(Theme.heading).foregroundStyle(Glass.primary).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            Button(action: refresh) {
                WindowIcon(kind: .refresh).foregroundStyle(Glass.secondary).opacity(checking ? 0.4 : 1)
                    .frame(width: 24, height: 24)
                    .overlay {
                        if keyboard && focused == Self.refreshFocus { RoundedRectangle(cornerRadius: 6).strokeBorder(Glass.secondary, lineWidth: 2) }
                    }
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain).disabled(checking)
            // macOS focuses this first and would draw a box around it every time the popover opens.
            .focusEffectDisabled().focused($focused, equals: Self.refreshFocus)
            .help(checking ? "Checking" : "Refresh").accessibilityLabel(checking ? "Checking" : "Refresh")
        }
        .padding(.horizontal, 12).frame(height: Self.headerHeight)
    }

    private func refresh() {
        guard !dashboard.isDemo else { return }
        dashboard.store.refreshNow()
    }

    /// The tool to use while another one is low
    private func suggestion(_ tip: Suggestion) -> some View {
        Button { openTool(tip.row.id) } label: {
            HStack(spacing: 8) {
                ToolMark(service: tip.row.service, size: 16).foregroundStyle(Glass.primary)
                Text(tip.text).font(Theme.bodyMedium).foregroundStyle(Glass.primary).monospacedDigit().lineLimit(1)
                Spacer(minLength: 0)
                WindowIcon(kind: .chevron, size: 14).foregroundStyle(Glass.secondary).rotationEffect(.degrees(-90))
            }
            .padding(.horizontal, 8).frame(height: 32)
            .background(Glass.control, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).focusEffectDisabled()
        .accessibilityHint("Opens \(tip.row.name)")
        .padding(.horizontal, 12).frame(height: Self.tipHeight, alignment: .top)
    }

    private var columns: some View {
        HStack(spacing: 0) {
            Spacer()
            ForEach(dashboard.filter == .all ? ["Now", "Week"] : [dashboard.filter.rawValue], id: \.self) {
                Text($0).frame(width: Self.columnWidth, alignment: .leading)
            }
        }
        .font(Theme.meta).foregroundStyle(Glass.secondary)
        .padding(.horizontal, 12).frame(height: Self.columnsHeight)
        .overlay(alignment: .bottom) { GlassLine() }
        // Each row says the name of its limits.
        .accessibilityHidden(true)
    }

    private var noMatch: some View {
        let kind = switch dashboard.filter { case .all: "a"; case .hourly: "an hourly"; case .daily: "a daily"; case .weekly: "a weekly" }
        return Text("No tool has \(kind) limit").font(Theme.body).foregroundStyle(Glass.secondary)
            .frame(height: Self.columnsHeight + Self.rowHeight)
    }

    // MARK: Rows

    private func list(_ items: [ListItem]) -> some View {
        let full = CGFloat(items.count) * Self.rowHeight + PopoverAddRow.height
        let tip = dashboard.suggestion == nil ? 0 : Self.tipHeight
        let chrome = Self.headerHeight + Self.filterHeight + tip + Self.columnsHeight + Self.footerHeight
        let room = max(Self.rowHeight, maxHeight - chrome - (items.isEmpty ? Self.rowHeight : 0))
        return ScrollViewReader { scroller in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, row in item(row, index, items) }
                    PopoverAddRow(hovered: drag == nil && hovered == Self.addFocus, focused: keyboard && focused == Self.addFocus, action: openConnect)
                        .modifier(reachable(Self.addFocus, openConnect))
                }.coordinateSpace(.named(Self.listSpace))
            }
            .scrollDisabled(full <= room)
            .frame(height: min(full, room))
            .onChange(of: drag?.move.target) { _, target in
                if let target, items.indices.contains(target) { scroller.scrollTo(items[target].id) }
            }
            .onChange(of: focused) { _, id in
                if NSApp.currentEvent?.type == .keyDown, let id { scroller.scrollTo(id) }
            }
        }
    }

    @ViewBuilder private func item(_ item: ListItem, _ index: Int, _ items: [ListItem]) -> some View {
        switch item {
        case .read(let row):
            placed(read(row), item, index, items) { open(row) } menu: { Button("Hide") { hide(row) } }
                .accessibilityAction(named: "Hide") { hide(row) }
        case .hand(let tool):
            placed(HandPopoverRow(tool: tool, now: dashboard.now, hovered: drag == nil && hovered == tool.id, lifted: drag?.id == tool.id,
                                  focused: keyboard && drag?.id != tool.id && focused == tool.id) { updating = tool },
                   item, index, items) { updating = tool } menu: {
                Button("Update") { updating = tool }
                if let link = tool.link { Button("Open usage page") { openURL(link) } }
            }
        }
    }

    private func read(_ row: ToolRow) -> some View {
        let lifted = drag?.id == row.id, store = dashboard.store
        return PopoverRow(row: row, now: dashboard.now, filter: dashboard.filter, hovered: drag == nil && hovered == row.id,
                          lifted: lifted, focused: keyboard && !lifted && focused == row.id, canRetry: store.online && store.jobs[row.account] == nil) { action in
            switch action {
            case .signIn: onSignIn(row.account)
            case .retry: store.retry(row.account)
            }
        }
        .onTapGesture { open(row) }
    }

    /// What every row can do: hover, focus, keys, its menu and being dragged.
    private func placed(_ content: some View, _ row: ListItem, _ index: Int, _ items: [ListItem], open: @escaping () -> Void,
                        @ViewBuilder menu: () -> some View) -> some View {
        let lifted = drag?.id == row.id
        return content
        .offset(y: drag?.move.offset(index) ?? 0)
        .animation(lifted || reduceMotion ? nil : .snappy(duration: 0.2), value: drag?.move.target)
        .zIndex(lifted ? 1 : 0)
        .onHover { inside in
            if inside { hovered = row.id } else if hovered == row.id { hovered = nil }
        }
        .gesture(dragging(row, index, items))
        .contextMenu {
            Button("Move up") { move(row.id, to: index - 1) }.disabled(index == 0)
            Button("Move down") { move(row.id, to: index + 1) }.disabled(index == items.count - 1)
            Divider()
            menu()
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused, equals: row.id)
        .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
            keyboard = true
            let next = index + (press.key == .upArrow ? -1 : 1)
            guard drag == nil else { return .handled }
            if !press.modifiers.contains(.option) { step(row.id, next - index) }
            else if items.indices.contains(next) { move(row.id, to: next) }
            return .handled
        }
        .onKeyPress(keys: [.return, .space]) { _ in open(); return .handled }
        .accessibilityAction { open() }
        .accessibilityAction(named: "Move up") { move(row.id, to: index - 1) }
        .accessibilityAction(named: "Move down") { move(row.id, to: index + 1) }
    }

    /// Hover, focus and keys for the rows that can't be dragged
    private func reachable(_ id: String, _ action: @escaping () -> Void) -> PopoverReachable {
        PopoverReachable(id: id, hovered: $hovered, focused: $focused, step: { keyboard = true; step(id, $0) }, action: action)
    }

    /// Moves the focus through everything in the list, the last row included.
    private func step(_ id: String, _ distance: Int) {
        let ids = items.map(\.id) + [Self.addFocus]
        guard let index = ids.firstIndex(of: id), ids.indices.contains(index + distance) else { return }
        focused = ids[index + distance]
    }

    private func open(_ row: ToolRow) {
        dashboard.open = row.id
        openWindow()
    }

    private func hide(_ row: ToolRow) { dashboard.prefs.hidden.insert(row.account.rawValue) }

    private func move(_ id: String, to index: Int) { animate { dashboard.move(id, to: index) } }

    // MARK: Dragging

    private func dragging(_ row: ListItem, _ index: Int, _ items: [ListItem]) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.listSpace))
            .updating($pressing) { _, down, _ in down = true }
            .onChanged { value in
                guard !cancelled else { return }
                if drag == nil {
                    drag = Drag(id: row.id, order: items.map(\.id),
                                move: PopoverReorder(count: items.count, from: index, rowHeight: Self.rowHeight))
                    watchEscape()
                }
                drag?.move.pointer = value.location.y - value.startLocation.y
            }
            .onEnded { _ in
                guard let drag else { return }
                animate {
                    self.drag = nil
                    if drag.move.target != drag.move.from { dashboard.move(drag.id, to: drag.move.target) }
                }
            }
    }

    /// Takes Escape for the length of the drag, so it cancels the drag and the popover stays open.
    private func watchEscape() {
        guard escape == nil else { return }
        escape = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53 else { return event }
            cancelled = true
            animate { drag = nil }
            return nil
        }
    }

    private func endDrag() {
        if let escape { NSEvent.removeMonitor(escape) }
        escape = nil
        if drag != nil { drag = nil }
        cancelled = false
    }

    // MARK: Empty

    private var empty: some View {
        let hidden = dashboard.tools.isEmpty && !dashboard.prefs.hidden.isEmpty
        return VStack(spacing: 20) {
            CatFace(mood: .sad, size: 64, white: true)
            VStack(spacing: 8) {
                Text(hidden ? "Every tool is hidden" : "No tools connected yet").font(Theme.heading).foregroundStyle(Glass.primary)
                Text(hidden ? "Show one to see what’s left" : "Connect one to see what’s left").font(Theme.body).foregroundStyle(Glass.secondary)
            }
            Button(hidden ? "Open settings" : "Connect a tool", action: hidden ? openSettings : openConnect)
                .buttonStyle(PopoverButtonStyle(strong: true))
        }.padding(.vertical, 32)
    }

    // MARK: Footer

    private func footer(sorting: Bool, outdated: Int) -> some View {
        HStack(spacing: 8) {
            if sorting { sortMenu(outdated) }
            Spacer()
            Menu {
                Button("Refresh", action: refresh).disabled(!dashboard.store.jobs.isEmpty)
                Button("Settings", action: openSettings)
                Divider()
                Button("Quit") { NSApp.terminate(nil) }
            } label: {
                Image(systemName: "ellipsis").font(Theme.bodyMedium).foregroundStyle(Glass.secondary)
                    .frame(width: 24, height: 24).contentShape(Rectangle())
            }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
            .help("More").accessibilityLabel("More")
            Button("Open window", action: openWindow).buttonStyle(PopoverButtonStyle())
        }
        .padding(.leading, 12).padding(.trailing, 8).frame(height: Self.footerHeight)
        .overlay(alignment: .top) { GlassLine() }
    }

    private func sortMenu(_ outdated: Int) -> some View {
        let note = WindowWords.outdated(outdated)
        @Bindable var prefs = dashboard.prefs
        return Menu {
            Picker("Sort by", selection: $prefs.sort) {
                ForEach(SortOrder.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.inline)
        } label: {
            HStack(spacing: 4) {
                Text(note ?? dashboard.prefs.sort.rawValue).font(Theme.metaMedium).monospacedDigit()
                if note == nil { WindowIcon(kind: .chevron, size: 12) }
            }
            .foregroundStyle(Glass.secondary).frame(height: 24).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("Sort by")
        .accessibilityLabel([note, "Sort by \(dashboard.prefs.sort.rawValue)"].compactMap { $0 }.joined(separator: ", "))
    }
}

private struct PopoverReachable: ViewModifier {
    let id: String
    @Binding var hovered: String?
    var focused: FocusState<String?>.Binding
    let step: (Int) -> Void, action: () -> Void

    func body(content: Content) -> some View {
        content
            .onHover { inside in if inside { hovered = id } else if hovered == id { hovered = nil } }
            .focusable().focusEffectDisabled().focused(focused, equals: id)
            .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
                step(press.key == .upArrow ? -1 : 1)
                return .handled
            }
            .onKeyPress(keys: [.return, .space]) { _ in action(); return .handled }
            .id(id)
    }
}
