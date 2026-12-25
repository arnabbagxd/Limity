import AppKit
import Observation
import ServiceManagement
import SwiftUI

/// The only place in the code that names the app. `build-app.sh` has the other one.
let appName = "Limity"

/// Settings that are never written anywhere, for sample data and previews.
final class ForgetfulDefaults: UserDefaults {
    static func make() -> UserDefaults { ForgetfulDefaults(suiteName: "limits2.none")! }
    override func set(_ value: Any?, forKey key: String) {}
    override func set(_ value: Bool, forKey key: String) {}
}

/// The accounts the person chose to connect. Empty until they pick one.
@MainActor @Observable final class Connections {
    @ObservationIgnored private let defaults: UserDefaults
    /// Told when a tool gets its first account or loses its last one
    @ObservationIgnored var changed: (Service, _ added: Bool) -> Void = { _, _ in }
    private(set) var accounts: Set<Account> {
        didSet { defaults.set(accounts.map(\.rawValue).sorted(), forKey: "connected") }
    }

    init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        accounts = Set((defaults.stringArray(forKey: "connected") ?? []).compactMap(Account.init(rawValue:)))
    }

    var services: Set<Service> { Set(accounts.map(\.service)) }
    func contains(_ account: Account) -> Bool { accounts.contains(account) }
    func add(_ account: Account) {
        let known = services.contains(account.service)
        if accounts.insert(account).inserted, !known { changed(account.service, true) }
    }
    func remove(_ account: Account) {
        if accounts.remove(account) != nil, !services.contains(account.service) { changed(account.service, false) }
    }
}

/// What the app can do beyond showing numbers. Settings and Connect share one.
@MainActor @Observable final class ShellModel {
    let dashboard: Dashboard
    let connections: Connections
    let connector: Connector
    let navigator = Navigator()
    let updates: Updates
    let notices: Notices

    init(_ dashboard: Dashboard, connections: Connections? = nil, connector: Connector? = nil, updates: Updates? = nil,
         notices: Notices? = nil) {
        self.dashboard = dashboard
        self.notices = notices ?? Notices()
        self.updates = updates ?? .demo(dashboard.prefs)
        let connections = connections ?? Connections(ForgetfulDefaults.make())
        self.connections = connections
        self.connector = connector ?? Connector(store: dashboard.store, connections: connections)
    }

    // MARK: Open at login

    func readLogin() {
        guard !dashboard.isDemo else { return }
        dashboard.store.loginEnabled = SMAppService.mainApp.status == .enabled
    }

    func setLogin(_ on: Bool) {
        guard !dashboard.isDemo else { return }
        let store = dashboard.store, service = SMAppService.mainApp
        do {
            if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            else if on { try service.register() }
            else { try service.unregister() }
            store.loginError = false
        } catch { store.loginError = true }
        store.loginEnabled = service.status == .enabled
    }
}

extension Dashboard {
    /// The tool shown when the menu bar follows one tool. The same one `share` reads.
    var oneTool: ToolRow? {
        let tools = tools
        return row(prefs.chosen) ?? tools.first { $0.counts && $0.left(now) != nil } ?? tools.first
    }

    /// The row with this id. Antigravity's ids change between one plain row and one for each pool, so any row of it will do.
    func row(_ id: String) -> ToolRow? {
        let tools = tools
        return tools.first { $0.id == id } ?? ToolPage.account(id).flatMap { account in tools.first { $0.account == account } }
    }

    /// Follows one tool, and remembers which, so signing out of it never shows another one in its place.
    func followOne() {
        if row(prefs.chosen) == nil, let id = oneTool?.id { prefs.chosen = id }
        prefs.mode = .one
    }
}

/// What the one menu bar item shows and says.
struct MenuBarStatus: Equatable {
    /// The picture: the cat, or the logo when there is a `mark`
    var showsCat: Bool
    /// The tool whose logo takes the cat's place
    var mark: Service?
    var text: String
    var label: String

    @MainActor init(_ dashboard: Dashboard) {
        let prefs = dashboard.prefs
        showsCat = prefs.showCat || !prefs.showPercent
        mark = prefs.mode == .one ? dashboard.oneTool?.service : nil
        text = prefs.showPercent ? dashboard.menuText : ""
        guard dashboard.share != nil else {
            let chosen = prefs.mode == .one ? dashboard.row(prefs.chosen) : nil
            label = chosen.map { "No reading for " + $0.name } ?? appName + ", no usage read yet"
            return
        }
        let left = dashboard.menuText + " left"
        switch prefs.mode {
        case .average: label = left + " across all tools"
        case .lowest: label = left + " on " + (dashboard.lowestTool?.name ?? "") + ", the lowest tool"
        case .one: label = left + " on " + (dashboard.oneTool?.name ?? "")
        }
    }
}

/// The Dock icon in the chosen colour. Finder keeps the orange one, because changing the bundle would break its signature.
enum DockIcon {
    @MainActor static func image(_ color: CatColor) -> NSImage? {
        // Apple's icon grid: 824 of 1024 points, centred
        let renderer = ImageRenderer(content: AppIconArt(size: 412, background: color.color).padding(50))
        renderer.scale = 2
        return renderer.nsImage
    }
}

// MARK: Controls shared by Settings and Connect

struct ShellSwitch: ToggleStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 12) {
                configuration.label
                Spacer(minLength: 0)
                Capsule().fill(configuration.isOn ? Theme.action : Theme.track)
                    .frame(width: 32, height: 20)
                    .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                        Circle().fill(configuration.isOn ? Theme.actionText : Theme.muted).padding(2)
                    }
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain).opacity(enabled ? 1 : 0.5)
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

struct ShellButton: ButtonStyle {
    var strong = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Theme.bodyMedium).lineLimit(1)
            .foregroundStyle(strong ? Theme.actionText : Theme.primary)
            .padding(.horizontal, 14).frame(height: 28)
            .background(strong ? Theme.action : Theme.control, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle()).opacity(configuration.isPressed ? 0.7 : 1)
    }
}

struct Hairline: View {
    var body: some View { Theme.hairline.frame(height: 1).accessibilityHidden(true) }
}
