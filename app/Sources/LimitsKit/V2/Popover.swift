import AppKit
import SwiftUI

struct PopoverView: View {
    nonisolated static let width: CGFloat = 320, rowHeight: CGFloat = 40, columnWidth: CGFloat = 52
    /// Eight tools, then the list scrolls
    nonisolated static let tallest: CGFloat = 460
    private static let headerHeight: CGFloat = 48, filterHeight: CGFloat = 32, columnsHeight: CGFloat = 20
    private static let footerHeight: CGFloat = 40, listSpace = "popover list", refreshFocus = "refresh button"

    @Bindable var dashboard: Dashboard
    private let maxHeight: CGFloat
    private let openWindow: () -> Void, openSettings: () -> Void, openConnect: () -> Void
    private let onSignIn: (Service) -> Void

    /// Rows keep the order they had when the drag began, even if a new reading arrives.
    private struct Drag { let id: String; let order: [String]; var move: PopoverReorder }
    @State private var drag: Drag?
    /// Escape was pressed, so ignore the rest of this drag.
    @State private var cancelled = false
    @GestureState private var pressing = false
    @State private var escape: Any?
    @State private var hovered: String?
    @FocusState private var focused: String?
    /// The focus outline is only for people using the keyboard.
    @State private var keyboard = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(dashboard: Dashboard, maxHeight: CGFloat = PopoverView.tallest, openWindow: @escaping () -> Void = {},
         openSettings: @escaping () -> Void = {}, onSignIn: ((Service) -> Void)? = nil, openConnect: (() -> Void)? = nil) {
        self.dashboard = dashboard
        self.maxHeight = maxHeight
        self.openWindow = openWindow
        self.openSettings = openSettings
        self.onSignIn = onSignIn ?? { dashboard.store.signIn($0) }
        self.openConnect = openConnect ?? openSettings
    }

    private var rows: [ToolRow] {
        let all = dashboard.rows
        guard let drag else { return all }
        return drag.order.compactMap { id in all.first { $0.id == id } }
    }

    var body: some View {
        let rows = rows, tools = dashboard.tools
        let connected = tools.contains { text($0).connected }
        VStack(spacing: 0) {
            if connected {
                header
                PopoverFilter(filter: $dashboard.filter)
                    .padding(.horizontal, 12).frame(height: Self.filterHeight, alignment: .top)
                if rows.isEmpty { noMatch } else { columns; list(rows) }
            } else { empty }
            footer(sorting: connected, outdated: tools.filter { text($0).outdated }.count)
        }
        .frame(width: Self.width)
        .fixedSize()
        .onChange(of: focused) { keyboard = NSApp.currentEvent?.type == .keyDown }
        .onChange(of: Set(rows.map(\.id))) { endDrag() }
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
            VStack(alignment: .leading, spacing: 0) {
                Text(dashboard.popoverHeadline).font(Theme.bodyMedium).foregroundStyle(Glass.primary).frame(height: 18)
                    .accessibilityAddTraits(.isHeader)
                Text(dashboard.popoverSubline).font(Theme.meta).foregroundStyle(Glass.secondary).frame(height: 16)
            }
            .lineLimit(1).minimumScaleFactor(0.85)
            .frame(maxWidth: .infinity, alignment: .leading)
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
        dashboard.store.refresh(all: true)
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
        .overlay(alignment: .bottom) { Glass.line.frame(height: 1) }
        // Each row says the name of its limits.
        .accessibilityHidden(true)
    }

    private var noMatch: some View {
        let kind = switch dashboard.filter { case .all: "a"; case .hourly: "an hourly"; case .daily: "a daily"; case .weekly: "a weekly" }
        return Text("No tool has \(kind) limit").font(Theme.body).foregroundStyle(Glass.secondary)
            .frame(height: Self.columnsHeight + Self.rowHeight)
    }

    // MARK: Rows

    private func list(_ rows: [ToolRow]) -> some View {
        let full = CGFloat(rows.count) * Self.rowHeight
        let chrome = Self.headerHeight + Self.filterHeight + Self.columnsHeight + Self.footerHeight
        let room = max(Self.rowHeight, maxHeight - chrome)
        return ScrollViewReader { scroller in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in item(row, index, rows) }
                }.coordinateSpace(.named(Self.listSpace))
            }
            .scrollDisabled(full <= room)
            .frame(height: min(full, room))
            .onChange(of: drag?.move.target) { _, target in
                if let target, rows.indices.contains(target) { scroller.scrollTo(rows[target].id) }
            }
            .onChange(of: focused) { _, id in
                if NSApp.currentEvent?.type == .keyDown, let id { scroller.scrollTo(id) }
            }
        }
    }

    private func item(_ row: ToolRow, _ index: Int, _ rows: [ToolRow]) -> some View {
        let lifted = drag?.id == row.id, store = dashboard.store
        return PopoverRow(row: row, now: dashboard.now, filter: dashboard.filter, hovered: drag == nil && hovered == row.id,
                          lifted: lifted, focused: keyboard && !lifted && focused == row.id, separator: index < rows.count - 1,
                          canRetry: store.online && store.jobs[row.service] == nil) { action in
            switch action {
            case .signIn: onSignIn(row.service)
            case .retry: store.retry(row.service)
            }
        }
        .offset(y: drag?.move.offset(index) ?? 0)
        .animation(lifted || reduceMotion ? nil : .snappy(duration: 0.2), value: drag?.move.target)
        .zIndex(lifted ? 1 : 0)
        .onHover { inside in
            if inside { hovered = row.id } else if hovered == row.id { hovered = nil }
        }
        .onTapGesture { open(row) }
        .gesture(dragging(row, index, rows))
        .contextMenu {
            Button("Move up") { move(row.id, to: index - 1) }.disabled(index == 0)
            Button("Move down") { move(row.id, to: index + 1) }.disabled(index == rows.count - 1)
            Divider()
            Button("Hide") { hide(row) }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused, equals: row.id)
        .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
            keyboard = true
            let next = index + (press.key == .upArrow ? -1 : 1)
            guard drag == nil, rows.indices.contains(next) else { return .handled }
            if press.modifiers.contains(.option) { move(row.id, to: next) } else { focused = rows[next].id }
            return .handled
        }
        .onKeyPress(keys: [.return, .space]) { _ in open(row); return .handled }
        .accessibilityAction { open(row) }
        .accessibilityAction(named: "Move up") { move(row.id, to: index - 1) }
        .accessibilityAction(named: "Move down") { move(row.id, to: index + 1) }
        .accessibilityAction(named: "Hide") { hide(row) }
    }

    private func open(_ row: ToolRow) {
        dashboard.open = row.id
        openWindow()
    }

    private func hide(_ row: ToolRow) { dashboard.prefs.hidden.insert(row.service.rawValue) }

    private func move(_ id: String, to index: Int) { animate { dashboard.move(id, to: index) } }

    // MARK: Dragging

    private func dragging(_ row: ToolRow, _ index: Int, _ rows: [ToolRow]) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(Self.listSpace))
            .updating($pressing) { _, down, _ in down = true }
            .onChanged { value in
                guard !cancelled else { return }
                if drag == nil {
                    drag = Drag(id: row.id, order: rows.map(\.id),
                                move: PopoverReorder(count: rows.count, from: index, rowHeight: Self.rowHeight))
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
        return VStack(spacing: 12) {
            Text(hidden ? "Every tool is hidden" : "Connect a tool to see how much you have left")
                .font(Theme.body).foregroundStyle(Glass.secondary)
            Button(hidden ? "Open settings" : "Connect a tool", action: hidden ? openSettings : openConnect)
                .buttonStyle(PopoverButtonStyle())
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
        .overlay(alignment: .top) { Glass.line.frame(height: 1) }
    }

    private func sortMenu(_ outdated: Int) -> some View {
        let note = outdated == 0 ? nil : outdated == 1 ? "1 tool not up to date" : "\(outdated) tools not up to date"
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
