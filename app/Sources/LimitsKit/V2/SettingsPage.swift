import AppKit
import SwiftUI

struct SettingsPage: View {
    let shell: ShellModel
    @State private var previews = MenuBarPreviews()
    @State private var anchor = NSView()

    private var dashboard: Dashboard { shell.dashboard }

    var body: some View {
        VStack(spacing: 0) {
            PageBar(title: "Settings")
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    menuBar
                    alerts
                    general
                    updates
                }.padding(.bottom, 16)
            }
        }
        .foregroundStyle(Theme.primary).font(Theme.body)
        .toggleStyle(ShellSwitch())
        .background(Theme.window)
        .onAppear { shell.readLogin() }
        .task { await shell.notices.read() }
    }

    // MARK: Menu bar

    @ViewBuilder private var menuBar: some View {
        @Bindable var prefs = dashboard.prefs
        Text("What the menu bar shows").font(Theme.heading).frame(height: 20).padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 12)
            .accessibilityAddTraits(.isHeader)
        choice(.average, "All tools together", "One average number for everything you use")
        Hairline()
        choice(.lowest, "Lowest tool", "Whichever tool is closest to running out")
        Hairline()
        choice(.one, "One tool", chosenName.map { "Always \($0), with its own icon" } ?? "Any tool you pick")
        Hairline()
        row { Toggle(prefs.mode == .one ? "Show the icon" : "Show the cat", isOn: $prefs.showCat) }
        Hairline()
        row { Toggle("Show the percentage", isOn: $prefs.showPercent) }
        Hairline()
        row { Toggle("Let the cat move", isOn: $prefs.catMoves).disabled(prefs.mode == .one || !prefs.showCat && prefs.showPercent) }
        row(52) {
            Text("Cat color").accessibilityHidden(true)
            Spacer(minLength: 0)
            CatColorPicker(color: $prefs.catColor)
        }
    }

    private var chosenID: String? { dashboard.oneTool?.id }
    private var chosenName: String? { dashboard.oneTool?.name }

    private func choice(_ mode: MenuBarMode, _ title: String, _ detail: String) -> some View {
        let selected = dashboard.prefs.mode == mode
        let sample = previews.board(mode, dashboard)
        return HStack(spacing: 8) {
            Button { pick(mode) } label: {
                HStack(spacing: 12) {
                    Circle().strokeBorder(selected ? Theme.action : Theme.lineStrong, lineWidth: selected ? 5 : 1)
                        .frame(width: 16, height: 16)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(Theme.bodyMedium)
                        Text(detail).font(Theme.meta).foregroundStyle(Theme.secondary)
                    }.lineLimit(1)
                    Spacer(minLength: 0)
                }.padding(.leading, 24).frame(height: 60).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title), \(detail), now \(sample.menuText)")
            .accessibilityAddTraits(selected ? .isSelected : [])
            if mode == .one, selected, !dashboard.tools.isEmpty { toolMenu }
            MenuBarSample(share: sample.share, mark: MenuBarStatus(sample).mark, text: sample.menuText, prefs: dashboard.prefs)
                .accessibilityHidden(true).padding(.trailing, 24)
                .contentShape(Rectangle()).onTapGesture { pick(mode) }
        }
    }

    private func pick(_ mode: MenuBarMode) {
        if mode == .one { dashboard.followOne() } else { dashboard.prefs.mode = mode }
    }

    private var toolMenu: some View {
        let chosen = dashboard.tools.first { $0.id == chosenID }
        return Button { ToolMenu.make(dashboard).popUp(positioning: nil, at: NSPoint(x: 0, y: -4), in: anchor) } label: {
            HStack(spacing: 8) {
                if let chosen { ToolMark(service: chosen.service, size: 16) }
                Text(chosen?.name ?? "").font(Theme.bodyMedium).lineLimit(1)
                WindowIcon(kind: .chevron, size: 14).foregroundStyle(Theme.secondary)
            }
            .padding(.horizontal, 10).frame(height: 28)
            .background(Theme.control, in: RoundedRectangle(cornerRadius: 8)).contentShape(Rectangle())
        }
        .buttonStyle(.plain).fixedSize().background(MenuAnchor(view: anchor))
        .accessibilityLabel("Tool shown in the menu bar").accessibilityValue(chosen?.name ?? "")
    }

    // MARK: Alerts and general

    @ViewBuilder private var alerts: some View {
        @Bindable var prefs = dashboard.prefs
        Hairline()
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Alerts").font(Theme.heading).frame(height: 20).accessibilityAddTraits(.isHeader)
                if prefs.alerts, access == .denied { WarningLine("Notifications are off for \(appName) on this Mac") }
                else if prefs.alerts, access == .notAsked { Text("macOS asks for permission first").font(Theme.meta).foregroundStyle(Theme.secondary) }
                else if !prefs.alerts { Text("All alerts are off").font(Theme.meta).foregroundStyle(Theme.secondary) }
            }
            Spacer(minLength: 0)
            if prefs.alerts, access == .denied {
                Button("Open System Settings") { Notices.openSettings() }.buttonStyle(ShellButton())
            } else if prefs.alerts, access == .notAsked {
                Button("Turn on alerts") {
                    prefs.alertsOffered = true
                    Task { await shell.notices.ask() }
                }.buttonStyle(ShellButton())
            } else {
                Toggle(isOn: $prefs.alerts) { EmptyView() }.fixedSize().accessibilityLabel("Alerts")
            }
        }.padding(.horizontal, 24).padding(.top, 20).padding(.bottom, prefs.alerts && allowed ? 4 : 20)
        if prefs.alerts, allowed {
            row(52) { Toggle(isOn: $prefs.alertLow) { lines("When a tool is low", "And when it’s used up") } }
            row {
                Text("Alert me at").accessibilityHidden(true)
                Spacer(minLength: 0)
                SegmentPicker(label: "Alert me at", choices: Prefs.levels, chosen: $prefs.alertLevel, name: WindowWords.percent,
                              spoken: { WindowWords.percent($0) + " left" })
            }.disabled(!prefs.alertLow && !prefs.alertModel).opacity(prefs.alertLow || prefs.alertModel ? 1 : 0.5)
            row(52) { Toggle(isOn: $prefs.alertEarly) { lines("When a tool may run out early", "If it may be empty well before it resets") } }
            row(52) { Toggle(isOn: $prefs.alertModel) { lines("When one model is low", "Like Sonnet in Claude, which has its own weekly limit") } }
            row { Toggle("When a used-up tool is back", isOn: $prefs.alertBack) }
            row { Toggle("Before a banked reset expires", isOn: $prefs.alertBank) }
            row { Toggle("When a tool signs you out", isOn: $prefs.alertSignOut) }
        }
    }

    private var access: NoticeAccess { shell.notices.access }
    /// macOS lets alerts through, or the app shows its own.
    private var allowed: Bool { access != .denied && access != .notAsked }

    @ViewBuilder private var general: some View {
        @Bindable var prefs = dashboard.prefs
        let store = dashboard.store
        section("General")
        row {
            Text("Theme").accessibilityHidden(true)
            Spacer(minLength: 0)
            SegmentPicker(label: "Theme", choices: Look.allCases, chosen: $prefs.look, name: \.rawValue)
        }
        row { Toggle("Open at login", isOn: Binding { store.loginEnabled } set: { shell.setLogin($0) }) }
        if store.loginError {
            Text("Couldn’t change the login setting").font(Theme.meta).foregroundStyle(Theme.secondary)
                .padding(.horizontal, 24).padding(.bottom, 12)
        }
        row { Toggle("Show in the Dock", isOn: $prefs.showInDock) }
        ShortcutRow(prefs: prefs)
        row(52) {
            lines("Your readings stay on this Mac", "3 months of history, used for Activity and the run-out estimate")
                .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button("Show in Finder") {
                let folder = Status.file.deletingLastPathComponent()
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                NSWorkspace.shared.open(folder)
            }.buttonStyle(ShellButton()).disabled(dashboard.isDemo)
        }
        row(52) {
            Toggle(isOn: $prefs.shareUsage) {
                lines("Share anonymous usage", "Which features and tools people use. Your readings and chats are never sent")
            }
        }
    }

    @ViewBuilder private var updates: some View {
        @Bindable var prefs = dashboard.prefs
        let updates = shell.updates, status = updates.status(dashboard.now)
        section("Updates")
        row(52) { Toggle(isOn: $prefs.checkUpdates) { lines("Check for updates", "Once a day, on GitHub. Your readings are never sent") } }
        row(52) {
            lines([appName, updates.label].compactMap(\.self).joined(separator: " "), status.text)
                .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button(status.button) {
                if updates.release != nil { updates.present(true) } else { Task { await updates.check() } }
            }.buttonStyle(ShellButton()).disabled(updates.checking).opacity(updates.checking ? 0.5 : 1)
        }
    }

    private func lines(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(Theme.meta).foregroundStyle(Theme.secondary)
        }
    }

    // MARK: Layout

    @ViewBuilder private func section(_ title: String) -> some View {
        Hairline()
        Text(title).font(Theme.heading).frame(height: 20).padding(.horizontal, 24).padding(.top, 24).padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ height: CGFloat = 44, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 12) { content() }.padding(.horizontal, 24).frame(height: height)
    }
}

/// The tools the menu bar can follow, each with its logo and what is left. SwiftUI's menus can't line up the numbers.
@MainActor enum ToolMenu {
    static func make(_ dashboard: Dashboard) -> NSMenu {
        let menu = NSMenu(), chosen = dashboard.oneTool?.id, tools = dashboard.tools
        let font = NSFont.menuFont(ofSize: 0)
        let widest = tools.map { ($0.name as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
        let columns = NSMutableParagraphStyle()
        columns.tabStops = [NSTextTab(textAlignment: .right, location: widest.rounded(.up) + 64)]
        for row in tools {
            // The number the menu bar would show
            let share = row.counts ? row.left(dashboard.now) : nil, percent = share.map(WindowWords.percent) ?? "–"
            let title = NSMutableAttributedString(string: row.name + "\t", attributes: [.font: font, .paragraphStyle: columns])
            title.append(NSAttributedString(string: percent, attributes: [
                .font: NSFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .regular), .paragraphStyle: columns,
                .foregroundColor: share.map { $0 <= 0.2 } == true ? NSColor(Theme.lowText) : .secondaryLabelColor
            ]))
            let item = ToolMenuItem(row.name) { dashboard.prefs.chosen = row.id }
            item.attributedTitle = title
            item.image = LogoImage.image(row.service)
            item.state = row.id == chosen ? .on : .off
            item.setAccessibilityLabel(row.name + ", " + (share == nil ? "no number" : percent + " left"))
            menu.addItem(item)
        }
        return menu
    }
}

private final class ToolMenuItem: NSMenuItem {
    private let pick: () -> Void
    init(_ title: String, pick: @escaping () -> Void) {
        self.pick = pick
        super.init(title: title, action: #selector(picked), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError("Never archived") }
    @objc private func picked() { pick() }
}

/// Where the menu opens
private struct MenuAnchor: NSViewRepresentable {
    let view: NSView
    func makeNSView(context: Context) -> NSView { view }
    func updateNSView(_ view: NSView, context: Context) {}
}

/// Six colours to put behind the cat. Tab reaches the row, and the arrow keys change the choice.
struct CatColorPicker: View {
    @Binding var color: CatColor

    var body: some View {
        HStack(spacing: 8) {
            ForEach(CatColor.allCases) { option in
                Button { color = option } label: {
                    Circle().fill(option.color).frame(width: 20, height: 20)
                        .frame(width: 28, height: 28)
                        .overlay { if option == color { Circle().strokeBorder(Theme.primary, lineWidth: 2) } }
                        .contentShape(Circle())
                }
                .buttonStyle(.plain).focusable(false).help(option.name)
                .accessibilityLabel(option.name)
                .accessibilityAddTraits(option == color ? .isSelected : [])
            }
        }
        .focusable()
        .onMoveCommand { direction in
            if direction == .left { step(-1) } else if direction == .right { step(1) }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Cat color")
    }

    private func step(_ by: Int) {
        let all = CatColor.allCases
        color = all[min(max(all.firstIndex(of: color)! + by, 0), all.count - 1)]
    }
}

/// The menu bar item as it would look: one picture and one number.
private struct MenuBarSample: View {
    let share: Double?
    let mark: Service?
    let text: String
    let prefs: Prefs
    var body: some View {
        HStack(spacing: 6) {
            if prefs.showCat || !prefs.showPercent {
                Image(nsImage: mark.map(LogoImage.image) ?? Cat.image(share: share)).renderingMode(.template).foregroundStyle(Theme.primary)
            }
            if prefs.showPercent { Text(text).font(Theme.bodyMedium).monospacedDigit() }
        }
        .padding(.horizontal, 8).frame(height: 24)
        .background(Theme.control, in: RoundedRectangle(cornerRadius: 6))
    }
}

/// The same tools under each menu bar choice, so the previews can't disagree with the real item.
@MainActor private final class MenuBarPreviews {
    private var prefs: [MenuBarMode: Prefs] = [:]

    func board(_ mode: MenuBarMode, _ dashboard: Dashboard) -> Dashboard {
        let mine = prefs[mode] ?? {
            let new = Prefs(ForgetfulDefaults.make())
            new.mode = mode
            prefs[mode] = new
            return new
        }()
        if mine.chosen != dashboard.prefs.chosen { mine.chosen = dashboard.prefs.chosen }
        return Dashboard(store: dashboard.store, prefs: mine, history: dashboard.history, demo: dashboard.tools)
    }
}
