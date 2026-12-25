import AppKit
import SwiftUI

/// Every service in one list: sign in, or choose what the app shows.
struct ConnectPage: View {
    let shell: ShellModel

    private static let order: [Service] = [.claude, .codex, .gemini, .muse, .grok, .duet, .copilot, .antigravity]

    private var byHand: [HandTool] { shell.dashboard.prefs.byHand }
    private var ready: Bool { !shell.connections.accounts.isEmpty || !byHand.isEmpty }
    private var firstLaunch: Bool { !shell.dashboard.isDemo && !shell.dashboard.prefs.welcomed }

    var body: some View {
        // One main button at most: Done, then a sign-in that failed, then the first tool to try
        let accounts = Self.order.flatMap(shell.connector.accounts)
        let failed = accounts.first { ConnectStatus($0, shell).warns }
        let suggested = failed ?? (ready || busy ? nil : accounts.first { ConnectStatus($0, shell).button == .connect("Sign in") })
        let main = firstLaunch && ready ? nil : suggested
        VStack(spacing: 0) {
            PageBar(title: "Connect tools")
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if firstLaunch { start } else {
                        Text("You sign in on each tool’s own page. " + (shell.connections.accounts.isEmpty
                            ? "Nothing is checked until you choose a tool" : "Turn a tool off to hide it from the list"))
                            .font(Theme.body).foregroundStyle(Theme.secondary)
                            .padding(.horizontal, 24).padding(.bottom, 20)
                    }
                    ForEach(accounts, id: \.self) { account in
                        Hairline()
                        ConnectRow(account: account, shell: shell, strong: account == main)
                    }
                    Hairline()
                    other
                }.padding(.bottom, 16)
            }
        }
        .background(Theme.window)
        .onAppear { shell.connector.lookForTools() }
        // Back from installing something
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            shell.connector.lookForTools()
        }
    }

    private var busy: Bool {
        Self.order.flatMap(shell.connector.accounts).contains { [.checking, .browser, .window].contains(shell.connector.phase($0)) }
    }

    /// The first launch says what to do, then how to move on.
    private var start: some View {
        let names = Self.order.flatMap(shell.connector.accounts).filter(shell.connections.contains).map(shell.dashboard.prefs.name)
        let title = names.count == 1 ? names[0] + " is connected" : names.count > 1 ? Words.count(names.count) + " tools are connected"
            : byHand.isEmpty ? "Connect your first tool" : "You added " + Words.list(byHand.map(\.name))
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(Theme.title).foregroundStyle(Theme.primary).lineLimit(1).frame(height: 32)
                    .accessibilityAddTraits(.isHeader)
                Text(busy ? "Finish signing in, then come back here" : ready ? "Add another tool, or press Done to see your overview"
                    : "Sign in to one tool to start. You can add more later").font(Theme.body).foregroundStyle(Theme.secondary)
            }
            Spacer(minLength: 0)
            if ready {
                Button("Done", action: finish).buttonStyle(ShellButton(strong: true)).keyboardShortcut(.defaultAction).fixedSize()
            }
        }.padding(EdgeInsets(top: 8, leading: 24, bottom: 24, trailing: 24))
    }

    private func finish() {
        shell.dashboard.prefs.welcomed = true
        shell.navigator.go(.overview)
    }

    private var other: some View {
        ConnectLine(name: "My tool isn’t here",
                    caption: byHand.isEmpty ? "Add any AI tool yourself" : "You added " + Words.list(byHand.map(\.name))) {
            WindowIcon(kind: .plus).foregroundStyle(Theme.secondary)
        } controls: {
            Button("Add") { shell.navigator.go(.addTool(nil)) }.buttonStyle(ShellButton()).accessibilityLabel("Add a tool yourself")
        }
    }
}

/// What a row says and offers.
@MainActor struct ConnectStatus: Equatable {
    enum Button: Equatable { case connect(String), cancel, window, get }
    var caption: String
    var button: Button?
    /// What to do about a failed sign-in
    var hint: String?
    var warns = false
    /// Connected tools can be hidden and shown.
    var switches = false
    /// The sign-in failed, so the person can type the number in instead.
    var offersHand = false

    init(_ account: Account, _ shell: ShellModel) {
        let connected = shell.connections.contains(account)
        switches = connected
        switch shell.connector.phase(account) {
        case .checking: caption = "Checking usage"; button = .cancel; switches = false
        case .browser:
            let name = account.first && account.route == .window ? shell.connector.browserName : nil
            caption = name.map { "Sign in in \($0), then come back" } ?? "Waiting for your browser"
            button = .cancel; switches = false
        case .window:
            let stuck = shell.dashboard.store.stuck.contains(account)
            caption = stuck ? Connector.unreadable : "Finish in the sign-in window"
            if stuck { hint = "Finish signing in, or close the window and try again later" }
            button = .window; switches = false; warns = stuck
        case .missing: caption = Self.missing(account.service); button = .get
        case .note(let text):
            caption = text; button = .connect("Try again"); warns = true
            if text == Connector.unreadable {
                (hint, offersHand) = (Self.changed(account), true)
            }
            if text.hasPrefix("Sign-in ") {
                hint = account == .copilot ? "Run “gh auth login” in Terminal first, then try again"
                    : "Sign in on \(account.short)’s own page first, then try again"
                offersHand = true
            }
        case nil where connected && Self.unreadable(account, shell.dashboard):
            caption = Connector.unreadable; button = .connect("Try again"); warns = true
            (hint, offersHand) = (Self.changed(account), true)
        case nil where connected: (caption, button) = Self.connected(account, shell.dashboard)
        case nil where shell.connector.notInstalled.contains(account.service): caption = Self.missing(account.service); button = .get
        case nil: caption = account.service.routeText(in: account.first ? shell.connector.browserName : nil); button = .connect(account.route == .check ? "Check" : "Sign in")
        }
    }

    /// Someone with the Claude app, or Copilot in their editor, would not expect "not installed".
    private static func missing(_ service: Service) -> String {
        switch service {
        case .claude: "Needs Claude Code on this Mac"
        case .copilot: "Needs the GitHub command on this Mac"
        default: "Not installed on this Mac"
        }
    }

    private static func changed(_ account: Account) -> String {
        "You’re signed in, but \(appName) can’t read \(account.short)’s " + (account.route == .window ? "page" : "limits")
    }

    /// A connected tool that answers in a way the app doesn't know, most likely because its page changed.
    /// One bad answer is normal, so an earlier reading is trusted for a day first.
    private static func unreadable(_ account: Account, _ dashboard: Dashboard) -> Bool {
        guard !dashboard.prefs.hidden.contains(account.rawValue) else { return false }
        return dashboard.tools.contains { row in
            guard row.account == account else { return false }
            switch row.state {
            case .failed(.invalid): return true
            case .stale(.invalid, let since): return dashboard.now.timeIntervalSince(since) > 86_400
            default: return false
            }
        }
    }

    private static func connected(_ account: Account, _ dashboard: Dashboard) -> (String, Button?) {
        if dashboard.prefs.hidden.contains(account.rawValue) { return ("Hidden, not in your list or average", nil) }
        // Antigravity has a row for each pool. The lowest one speaks for it.
        let now = dashboard.now, rows = dashboard.tools.filter { $0.account == account }
        guard let row = rows.min(by: { ($0.left(now) ?? 2) < ($1.left(now) ?? 2) }) else { return ("Connected", nil) }
        // The week first, like the menu bar's number, unless a shorter limit has run out
        let window = row.window(.weekly, now) ?? row.tightest(now)
        let number = !row.empty(.all, now).isEmpty ? "used up" : window.map { $0.percent + " left" }
        switch row.state {
        case .ok: return ("Connected, " + (number ?? "no limits to show"), nil)
        case .checking: return ("Connected, checking usage", nil)
        case .offline: return ("Connected, you’re offline", nil)
        case .stale(_, let since):
            return ("Connected, " + (number.map { $0 + ", " } ?? "") + "last read " + PopoverText.time(since, now: now), nil)
        case .needsSignIn, .failed(.login), .failed(.challenge): return ("Signed out", .connect("Sign in"))
        case .notInstalled, .failed(.missing): return (missing(account.service), .get)
        case .unavailable(let why): return (why, nil)
        case .failed(let issue): return (issue.line, .connect("Try again"))
        }
    }
}

private struct ConnectRow: View {
    let account: Account
    let shell: ShellModel
    let strong: Bool
    @State private var typed = ""
    @State private var renaming = false
    @FocusState private var typing: Bool

    private var prefs: Prefs { shell.dashboard.prefs }
    private var name: String { prefs.name(account) }
    private var connected: Bool { shell.connections.contains(account) }

    /// Two rows with the same name can't be told apart, so both ask for one.
    private var unnamed: Bool {
        connected && prefs.accountNames[account.rawValue] == nil && shell.connector.accounts(account.service).filter(shell.connections.contains).count > 1
    }

    var body: some View {
        let status = ConnectStatus(account, shell), naming = status.switches && (unnamed || renaming)
        ConnectLine(name: naming ? account.short : name, caption: naming ? status.caption + ". Give this account a name" : status.caption, hint: status.hint, warns: status.warns) {
            ToolMark(service: account.service, size: 20)
        } controls: {
            if naming { nameField }
            if status.offersHand {
                Button("Track by hand", action: trackByHand).buttonStyle(ShellButton()).accessibilityLabel("Track \(name) by hand")
            }
            button(status.button)
            // An added account that couldn't be read has to be removable too.
            if !naming, status.switches || (!account.first && status.warns) { more }
            // Two buttons leave no room for the switch, so the menu has "Hide" then.
            if !naming, status.switches, !status.offersHand {
                Toggle("Show \(name)", isOn: shown).labelsHidden().toggleStyle(ConnectSwitch())
            }
        }
        .contentShape(Rectangle())
        .contextMenu { if connected { actions } }
        .onChange(of: shell.connector.phase(account)) {
            AccessibilityNotification.Announcement("\(name), \(ConnectStatus(account, shell).caption)").post()
        }
    }

    /// One word is enough: the tool's name comes before it.
    private var nameField: some View {
        let name = prefs.accountName(typed, for: account)
        return HStack(spacing: 12) {
            TextField("Name of this \(account.short) account", text: $typed, prompt: Text(account.first ? "Personal" : "Work").foregroundStyle(Theme.muted))
                .textFieldStyle(.plain).font(Theme.body).foregroundStyle(Theme.primary).focused($typing)
                .onSubmit(save).onExitCommand { renaming = false }
                .padding(.horizontal, 10).frame(width: 160, height: 28)
                .background(Theme.raised, in: RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(typing ? Theme.primary : Theme.lineStrong) }
            Button("Save", action: save).buttonStyle(ShellButton()).disabled(name == nil)
        }
    }

    private func save() {
        guard let name = prefs.accountName(typed, for: account) else { return }
        prefs.accountNames[account.rawValue] = name
        renaming = false
        typed = ""
    }

    private var more: some View {
        Menu { actions } label: {
            Image(systemName: "ellipsis").font(Theme.bodyMedium).foregroundStyle(Theme.secondary)
                .frame(width: 24, height: 24).contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .help("More").accessibilityLabel("More for \(name)")
    }

    @ViewBuilder private var actions: some View {
        if connected, account.service.severalAccounts {
            Button("Add another account") { if let next = shell.connector.another(account.service) { shell.connector.connect(next) } }
                .disabled(shell.connector.another(account.service) == nil)
        }
        if connected, prefs.accountNames[account.rawValue] != nil {
            Button("Rename") { typed = prefs.accountNames[account.rawValue] ?? ""; renaming = true; typing = true }
        }
        if connected, ConnectStatus(account, shell).offersHand { Button("Hide") { shown.wrappedValue = false } }
        Button("Disconnect", action: disconnect)
    }

    @ViewBuilder private func button(_ button: ConnectStatus.Button?) -> some View {
        switch button {
        case .cancel:
            Button("Cancel") { shell.connector.cancel(account) }.buttonStyle(ShellButton())
                .accessibilityLabel("Cancel \(name)")
        case .window:
            Button("Show window") { shell.dashboard.store.openWindow(account) }.buttonStyle(ShellButton())
                .accessibilityLabel("Show the \(name) sign-in window")
        case .get:
            // Only after a check said so. Otherwise coming back to the app looks for it again.
            if shell.connector.phase(account) == .missing || shell.connections.contains(account) { connect("Try again") }
            if let link = account.download {
                Link("Get it", destination: link).buttonStyle(ShellButton()).accessibilityLabel("Get \(name)")
            }
        case .connect(let title): connect(title)
        case nil: EmptyView()
        }
    }

    private func connect(_ title: String) -> some View {
        Button(title) { shell.connector.connect(account) }.buttonStyle(ShellButton(strong: strong))
            .accessibilityLabel("\(title), \(name)")
    }

    /// Opens the form for this tool, or its page when it is already on the list.
    private func trackByHand() {
        let mine = shell.dashboard.prefs.byHand.first { $0.tool?.service == account.service }
        shell.navigator.go(mine.map { .tool($0.id) } ?? .track(account.service))
    }

    private var shown: Binding<Bool> {
        let prefs = prefs
        return Binding { !prefs.hidden.contains(account.rawValue) } set: {
            if $0 { prefs.hidden.remove(account.rawValue) } else { prefs.hidden.insert(account.rawValue) }
        }
    }

    private func disconnect() {
        shell.connector.disconnect(account)
        // Connecting it again should show it.
        prefs.hidden.remove(account.rawValue)
        prefs.accountNames[account.rawValue] = nil
        // The next account in this place can be someone else's.
        if !account.first || shell.connector.accounts(account.service).contains(where: { $0 != account }) { shell.dashboard.history.forget(account.rawValue) }
    }
}

/// `ShellSwitch` without the space it leaves for a label.
private struct ConnectSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Toggle(isOn: configuration.$isOn) { EmptyView() }.toggleStyle(ShellSwitch()).frame(width: 32, alignment: .trailing)
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

private struct ConnectLine<Mark: View, Controls: View>: View {
    let name: String, caption: String
    var hint: String?
    var warns = false
    @ViewBuilder var mark: Mark
    @ViewBuilder var controls: Controls

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                mark.frame(width: 20).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(Theme.bodyMedium).foregroundStyle(Theme.primary)
                    HStack(spacing: 4) {
                        if warns { WindowIcon(kind: .warning, size: 14).foregroundStyle(Theme.primary) }
                        Text(caption).font(warns ? Theme.metaMedium : Theme.meta).foregroundStyle(warns ? Theme.primary : Theme.secondary)
                            .monospacedDigit().help(caption)
                    }
                    if let hint { Text(hint).font(Theme.meta).foregroundStyle(Theme.secondary).lineLimit(2).help(hint) }
                }.lineLimit(1)
            }.accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            HStack(spacing: 12) { controls }.fixedSize()
        }.padding(.horizontal, 24).frame(height: hint == nil ? 56 : 80)
    }
}
