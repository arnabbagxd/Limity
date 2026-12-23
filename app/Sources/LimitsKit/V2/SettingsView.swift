import AppKit
import SwiftUI

struct SettingsView: View {
    @Bindable var dashboard: Dashboard
    private let shell: ShellModel
    @State private var previews = MenuBarPreviews()

    init(dashboard: Dashboard, shell: ShellModel? = nil) {
        self.dashboard = dashboard
        self.shell = shell ?? ShellModel(dashboard)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                menuBar
                tools
                alerts
                general
            }.padding(.bottom, 8)
        }
        .foregroundStyle(Theme.primary).font(Theme.body)
        .toggleStyle(ShellSwitch())
        .frame(width: 520).background(Theme.window)
        .onAppear { shell.readLogin() }
    }

    // MARK: Menu bar

    @ViewBuilder private var menuBar: some View {
        @Bindable var prefs = dashboard.prefs
        heading("What the menu bar shows")
        choice(.average, "All tools together", "One average number for everything you use")
        Hairline()
        choice(.lowest, "Lowest tool", "Whichever tool is closest to running out")
        Hairline()
        choice(.one, "One tool", chosenName.map { "Always \($0), or any tool you pick" } ?? "Any tool you pick")
        if prefs.mode == .one, !dashboard.tools.isEmpty {
            Picker("Tool", selection: Binding(get: { chosenID ?? "" }, set: { prefs.chosen = $0 })) {
                ForEach(dashboard.tools) { Text($0.name).tag($0.id) }
            }
            .fixedSize().padding(.leading, 48).padding(.bottom, 12)
            .accessibilityLabel("Tool shown in the menu bar")
        }
        Hairline()
        row { Toggle("Show the cat", isOn: $prefs.showCat) }
        Hairline()
        row { Toggle("Show the percentage", isOn: $prefs.showPercent) }
        Hairline()
        row { Toggle("Let the cat move", isOn: $prefs.catMoves).disabled(!prefs.showCat && prefs.showPercent) }
        row {
            Text("Cat color").accessibilityHidden(true)
            Spacer(minLength: 0)
            CatColorPicker(color: $prefs.catColor)
        }
    }

    private var chosenID: String? {
        (dashboard.tools.first { $0.id == dashboard.prefs.chosen } ?? dashboard.tools.first)?.id
    }
    private var chosenName: String? { dashboard.tools.first { $0.id == chosenID }?.name }

    private func choice(_ mode: MenuBarMode, _ title: String, _ detail: String) -> some View {
        let selected = dashboard.prefs.mode == mode
        let sample = previews.board(mode, dashboard)
        return Button { dashboard.prefs.mode = mode } label: {
            HStack(spacing: 12) {
                Circle().strokeBorder(selected ? Theme.action : Theme.lineStrong, lineWidth: selected ? 5 : 1)
                    .frame(width: 16, height: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(Theme.bodyMedium)
                    Text(detail).font(Theme.meta).foregroundStyle(Theme.secondary)
                }
                Spacer(minLength: 0)
                MenuBarSample(share: sample.share, text: sample.menuText, prefs: dashboard.prefs)
            }.padding(.horizontal, 20).frame(height: 60).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(detail), now \(sample.menuText)")
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { dashboard.prefs.mode = mode }
    }

    // MARK: Tools

    private static let order: [Service] = [.claude, .codex, .gemini, .duet, .grok, .muse, .antigravity]

    @ViewBuilder private var tools: some View {
        section("Tools you see")
        ForEach(Self.order, id: \.self) { service in
            let mark = HStack(spacing: 12) {
                ToolMark(service: service, size: 20).foregroundStyle(Theme.primary).accessibilityHidden(true)
                Text(service.short)
            }
            row {
                if shell.connections.contains(service) {
                    Toggle(isOn: shown(service)) { mark }.accessibilityLabel("Show \(service.short)")
                } else {
                    mark
                    Spacer(minLength: 0)
                    Button("Connect") { shell.openConnect() }.buttonStyle(.plain)
                        .font(Theme.metaMedium).accessibilityLabel("Connect \(service.short)")
                }
            }
        }
    }

    private func shown(_ service: Service) -> Binding<Bool> {
        let prefs = dashboard.prefs
        return Binding { !prefs.hidden.contains(service.rawValue) } set: {
            if $0 { prefs.hidden.remove(service.rawValue) } else { prefs.hidden.insert(service.rawValue) }
        }
    }

    // MARK: Alerts and general

    @ViewBuilder private var alerts: some View {
        @Bindable var prefs = dashboard.prefs
        section("Alerts")
        row(52) { Toggle(isOn: $prefs.alertLow) { lines("When a tool is low", "At 20% left, and when it’s used up") } }
        row { Toggle("When a used-up tool is back", isOn: $prefs.alertBack) }
        row { Toggle("Before a banked reset expires", isOn: $prefs.alertBank) }
        row { Toggle("When a tool signs you out", isOn: $prefs.alertSignOut) }
    }

    @ViewBuilder private var general: some View {
        let store = dashboard.store
        section("General")
        row { Toggle("Open at login", isOn: Binding { store.loginEnabled } set: { shell.setLogin($0) }) }
        if store.loginError {
            Text("Couldn’t change the login setting").font(Theme.meta).foregroundStyle(Theme.secondary)
                .padding(.horizontal, 20).padding(.bottom, 12)
        }
        row(52) {
            lines("Your readings stay on this Mac", "8 weeks of history, used for the run-out estimate")
                .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button("Show in Finder") {
                let folder = Status.file.deletingLastPathComponent()
                try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                NSWorkspace.shared.open(folder)
            }.buttonStyle(ShellButton()).disabled(dashboard.isDemo)
        }
    }

    private func lines(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail).font(Theme.meta).foregroundStyle(Theme.secondary)
        }
    }

    // MARK: Layout

    private func heading(_ title: String) -> some View {
        Text(title).font(Theme.heading).padding(.horizontal, 20).padding(.top, 20).padding(.bottom, 12)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private func section(_ title: String) -> some View {
        Hairline()
        Text(title).font(Theme.heading).frame(height: 20).padding(.horizontal, 20).padding(.top, 24).padding(.bottom, 8)
            .accessibilityAddTraits(.isHeader)
    }

    private func row(_ height: CGFloat = 44, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(spacing: 12) { content() }.padding(.horizontal, 20).frame(height: height)
    }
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

/// The menu bar item as it would look: one cat and one number.
private struct MenuBarSample: View {
    let share: Double?
    let text: String
    let prefs: Prefs
    var body: some View {
        HStack(spacing: 6) {
            if prefs.showCat || !prefs.showPercent {
                Image(nsImage: Cat.image(share: share)).renderingMode(.template).foregroundStyle(Theme.primary)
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
