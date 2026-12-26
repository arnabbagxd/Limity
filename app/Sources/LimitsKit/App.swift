import AppKit
import Network
import SwiftUI

@MainActor public func runLimits() {
    if Messenger.wanted(CommandLine.arguments) { return Messenger.run() }
    let app = NSApplication.shared
    // Two copies would overwrite each other's history. Bring the first one forward instead.
    if !CommandLine.arguments.contains("--demo"), let first = firstCopy() {
        let done = DispatchSemaphore(value: 0)
        if let url = first.bundleURL { NSWorkspace.shared.openApplication(at: url, configuration: .init()) { _, _ in done.signal() } }
        _ = done.wait(timeout: .now() + 5)
        return
    }
    let delegate = App(arguments: CommandLine.arguments)
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}

/// A copy of this app that was already running. Of two opened at once, only the later one gives way.
@MainActor private func firstCopy() -> NSRunningApplication? {
    guard let id = Bundle.main.bundleIdentifier else { return nil }
    let me = NSRunningApplication.current
    func age(_ app: NSRunningApplication) -> (Date, pid_t) { (app.launchDate ?? .distantPast, app.processIdentifier) }
    return NSRunningApplication.runningApplications(withBundleIdentifier: id)
        .first { $0 != me && !$0.isTerminated && age($0) < age(me) }
}

@MainActor final class App: NSObject, NSApplicationDelegate {
    private let demo: Bool
    private let opensWindow: Bool, showsAlerts: Bool
    let dashboard: Dashboard
    let shell: ShellModel
    let windows: ShellWindows
    private let alerts: Alerts
    private let macNotices: MacNotices?
    /// Nil for sample data
    private let usage: Usage?
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = MenuPanel()
    private lazy var panel = AlertPanel(prefs: dashboard.prefs, screen: { [weak self] in self?.item.button?.window?.screen },
                                        open: { [weak self] in self?.openAlert($0) })
    private lazy var updateWindow = UpdateWindow(shell.updates, prefs: dashboard.prefs)
    private let monitor = NWPathMonitor()
    private var displayAsleep = false
    private let logs = LiveLogs()
    private var lookingAtLogs = false, allLogsSeen = Date.distantPast
    private var settling: Task<Void, Never>?
    private var refills = Refills()
    private var catVisible = true
    private var catFrame: NSImage?
    private lazy var cat = CatAnimator { [weak self] frame in
        guard let self else { return }
        catFrame = frame
        if catVisible { item.button?.image = frame }
    }

    private var store: Store { dashboard.store }

    init(arguments: [String]) {
        demo = arguments.contains("--demo")
        opensWindow = arguments.contains("--window")
        showsAlerts = demo && arguments.contains("--alerts")
        if demo {
            macNotices = nil
            dashboard = Dashboard.demo(prefs: Prefs(ForgetfulDefaults.make()))
            dashboard.store.locked = true
            // Shows "online" without looking at the network. The store is locked, so nothing is checked.
            dashboard.store.connectivity(true)
            let connections = Connections(ForgetfulDefaults.make())
            for tool in dashboard.tools { connections.add(tool.account) }
            shell = ShellModel(dashboard, connections: connections,
                               updates: .demo(dashboard.prefs, homebrew: arguments.contains("--homebrew"), installs: arguments.contains("--installs")))
            alerts = Alerts(ForgetfulDefaults.make())
            usage = nil
        } else {
            let mac = Notices.installed() ? MacNotices() : nil
            macNotices = mac
            dashboard = Dashboard(store: Store(), prefs: Prefs(), history: History())
            let connections = Connections()
            shell = ShellModel(dashboard, connections: connections,
                               connector: Connector(store: dashboard.store, connections: connections, browser: YourBrowser(), signOut: { await $0.signOut() }),
                               updates: Updates(dashboard.prefs), notices: Notices(mac))
            alerts = Alerts()
            usage = Usage(dashboard.prefs, connections: connections)
        }
        windows = ShellWindows(shell)
        super.init()
        shell.notices.fallback = { [weak self] in self?.panel.show($0) }
        // Before the app has finished opening, because a click on a notification can be what opened it.
        macNotices?.opened = { [weak self] in self?.openNotice($0) }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        item.button?.imagePosition = .imageLeading
        NSApp.mainMenu = mainMenu()
        store.asked = { [weak self] in self?.cat.smileBriefly() }
        drawItem()
        drawDockIcon()
        Look.follow(dashboard.prefs)
        shell.updates.present = { [weak self] in self?.updateWindow.show(asked: $0) }
        if !demo { goLive() }
        if !demo && !dashboard.prefs.welcomed { windows.show(.welcome) }
        else if opensWindow { windows.show(.overview) }
        // Sample data only: open the pop-up without a click, to check how it looks on a real desktop.
        if demo, CommandLine.arguments.contains("--popover") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.togglePopover() }
        }
        if demo, CommandLine.arguments.contains("--update") { Task { await shell.updates.checkIfDue(opening: true) } }
        if showsAlerts { panel.show(Array(dashboard.sampleAlerts().prefix(AlertDeck.most))) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        windows.show()
        store.refresh(opening: true)
        usage?.record(.opened(.window))
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationWillTerminate(_ notification: Notification) { shell.updates.closing() }

    /// Everything that touches the outside world. Never runs for sample data.
    private func goLive() {
        let connections = shell.connections, connector = shell.connector
        becameActive()
        NotificationCenter.default.addObserver(self, selector: #selector(becameActive), name: NSApplication.didBecomeActiveNotification, object: nil)
        watchLevel()
        HotKey.shared.pressed = { [weak self] in self?.togglePopover() }
        HotKey.shared.use(dashboard.prefs.shortcut)
        store.included = { connections.contains($0) }
        store.onResult = { [weak self] service, result in
            connector.finished(service, result)
            self?.settle()
        }
        store.onSignIn = { [weak self] service in
            self?.openConnect()
            connector.connect(service)
        }
        startBrowserLink()
        shell.readLogin()
        // Older versions didn't save which tool "One tool" meant.
        if dashboard.prefs.mode == .one, dashboard.prefs.chosen.isEmpty { dashboard.followOne() }
        for (name, action) in [(NSWorkspace.didWakeNotification, #selector(wake)),
                               (NSWorkspace.screensDidSleepNotification, #selector(displaySlept)),
                               (NSWorkspace.screensDidWakeNotification, #selector(displayWoke))] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: action, name: name, object: nil)
        }
        for name in [Notification.Name.NSSystemTimeZoneDidChange, .NSSystemClockDidChange,
                     NSLocale.currentLocaleDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(clock), name: name, object: nil)
        }
        monitor.pathUpdateHandler = { [store] path in
            Task { @MainActor in store.connectivity(path.status == .satisfied) }
        }
        monitor.start(queue: .main)
        let updates = shell.updates
        // Someone who is still setting up has just installed the newest version.
        if dashboard.prefs.welcomed { Task { await updates.checkIfDue(opening: true) } }
        repeating(3600) { _ in Task { await updates.checkIfDue() } }
        connections.changed = { [usage] in usage?.record($1 ? .connected($0) : .disconnected($0)) }
        countUsage()
        repeating(3600) { $0.usage?.checkIn() }
        repeating(Pace.usual) { $0.timedRefresh(all: false) }
        repeating(60) { $0.busyRefresh() }
        repeating(Pace.logs) { $0.followLogs() }
        repeating(3600) { $0.timedRefresh(all: true) }
        // Limits expire and "updated" times age between checks.
        repeating(60) {
            $0.store.now = Date()
            $0.reviewByHand()
        }
        dashboard.saved = { [weak self] in self?.reviewByHand() }
    }

    /// Counts this copy now, and again when setup starts or the switch in Settings changes.
    private func countUsage() {
        withObservationTracking {
            _ = dashboard.prefs.toldAboutUsage
            _ = dashboard.prefs.welcomed
            _ = dashboard.prefs.shareUsage
        } onChange: { [weak self] in
            Task { @MainActor in self?.countUsage() }
        }
        usage?.checkIn()
    }

    private func startBrowserLink() {
        let link = BrowserLink.shared
        link.version = BrowserLink.version(in: Bundle.main.url(forResource: "Extension", withExtension: nil))
        // The app may have moved or been updated since.
        let installed = !link.services.isEmpty || FileManager.default.fileExists(atPath: BrowserLink.copy().path)
        if installed, let browser = Browser.standard { _ = try? link.install(for: browser) }
        link.onConnect = { [store] in
            for service in link.services where store.included(Account(service)) { store.retry(Account(service)) }
        }
        link.start()
    }

    private func repeating(_ seconds: Double, _ work: @escaping @MainActor (App) -> Void) {
        let timer = Timer.scheduledTimer(withTimeInterval: seconds, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { if let self { work(self) } }
        }
        timer.tolerance = seconds / 20
    }

    private func timedRefresh(all: Bool) {
        guard !displayAsleep || UserDefaults.standard.bool(forKey: "refreshWhileDisplaySleeps") else { return }
        store.refresh(all: all)
    }

    private func busyRefresh() {
        guard !displayAsleep else { return }
        let saving = ProcessInfo.processInfo.isLowPowerModeEnabled
        // A window left open behind other apps isn't being looked at.
        let open = popover.isShown || NSApp.isActive && windows.window?.occlusionState.contains(.visible) == true
        store.refreshBusy { [dashboard] in dashboard.pause($0, saving: saving, open: open) }
    }

    private func followLogs() {
        guard !displayAsleep, !lookingAtLogs, store.online else { return }
        let saving = ProcessInfo.processInfo.isLowPowerModeEnabled
        let all = abs(allLogsSeen.timeIntervalSinceNow) >= Pace.allLogs
        guard all || !saving else { return }
        if all { allLogsSeen = Date() }
        // Only logs of tools the person connected
        let services = Set([Account.claude, .codex].filter { store.included($0) }.map(\.service))
        lookingAtLogs = true
        Task { [weak self, logs] in
            let news = await logs.look(services, all: all)
            self?.lookingAtLogs = false
            self?.store.heard(news, saving: saving)
        }
    }

    @objc private func wake() { store.refresh(all: true) }
    @objc private func displaySlept() { displayAsleep = true }
    @objc private func displayWoke() {
        displayAsleep = false
        store.refresh(opening: true)
    }
    @objc private func clock() { store.clockChanged() }

    /// Services answer one after another. Wait for all of them, so one notification covers everything.
    private func settle() {
        settling?.cancel()
        settling = Task { [weak self] in
            repeat {
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            } while self?.store.jobs.isEmpty == false
            guard let self else { return }
            dashboard.recordHistory()
            if refills.found(in: dashboard.tools) { cat.celebrate() }
            deliver(alerts.review(dashboard.tools, choices, now: dashboard.now)
                + alerts.review(byHand: dashboard.prefs.byHand, choices, now: dashboard.now))
        }
    }

    private var choices: Alerts.Choices {
        let prefs = dashboard.prefs
        return Alerts.Choices(low: prefs.alertLow, back: prefs.alertBack, bank: prefs.alertBank, signOut: prefs.alertSignOut,
                              early: prefs.alertEarly, model: prefs.alertModel, level: prefs.alertLevel)
    }

    private func reviewByHand() { deliver(alerts.review(byHand: dashboard.prefs.byHand, choices, now: dashboard.now)) }

    /// Reviewed even when alerts are off, so turning them on never brings up old news.
    private func deliver(_ events: [AlertEvent]) {
        guard dashboard.prefs.alerts, !events.isEmpty else { return }
        Task { await shell.notices.show(events) { [dashboard] in dashboard.screen(for: $0) } }
    }

    /// Limits that were already below a new level give no alert.
    private func watchLevel() {
        withObservationTracking { _ = dashboard.prefs.alertLevel } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.watchLevel()
                _ = self.alerts.review(self.dashboard.tools, self.choices, now: self.dashboard.now)
                _ = self.alerts.review(byHand: self.dashboard.prefs.byHand, self.choices, now: self.dashboard.now)
            }
        }
    }

    @objc private func becameActive() {
        Task {
            await shell.notices.read()
            AlertOffer.settle(shell.notices, dashboard.prefs)
        }
    }

    // MARK: The one menu bar item

    private func drawItem() {
        withObservationTracking {
            let status = MenuBarStatus(dashboard)
            guard let button = item.button else { return }
            drawPicture(status)
            button.font = .monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
            button.title = status.showsCat && !status.text.isEmpty ? " " + status.text : status.text
            button.setAccessibilityLabel(status.label)
            button.toolTip = status.label
        } onChange: { [weak self] in
            Task { @MainActor in self?.drawItem() }
        }
    }

    private func drawDockIcon() {
        withObservationTracking {
            NSApp.applicationIconImage = DockIcon.image(dashboard.prefs.catColor)
        } onChange: { [weak self] in
            Task { @MainActor in self?.drawDockIcon() }
        }
    }

    private func drawPicture(_ status: MenuBarStatus) {
        catVisible = status.showsCat && status.mark == nil
        cat.enabled = catVisible && dashboard.prefs.catMoves
        cat.update(share: dashboard.share)
        let picture = status.mark.map(LogoImage.image) ?? catFrame
        item.button?.image = status.showsCat ? picture : nil
    }

    @objc private func clicked() {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true { showItemMenu() }
        else { togglePopover() }
    }

    private func showItemMenu() {
        guard let button = item.button else { return }
        popover.close()
        let menu = NSMenu()
        add("Open window", #selector(openMain), to: menu)
        add("Refresh now", #selector(refresh), to: menu)
        add("Connect a tool", #selector(openConnect), to: menu)
        add("Settings", #selector(openSettings), to: menu)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit " + appName, action: #selector(NSApplication.terminate), keyEquivalent: "")
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 6), in: button)
    }

    private func togglePopover() {
        guard let button = item.button else { return }
        let content = PopoverView(dashboard: dashboard, maxHeight: min(PopoverView.tallest, MenuPanel.room(below: button)), openWindow: { [weak self] in
            self?.openMain()
        }, openSettings: { [weak self] in self?.openSettings() }, onSignIn: { [weak self] in
            self?.popover.close()
            self?.store.signIn($0)
        }, openConnect: { [weak self] in self?.openConnect() }, openTool: { [weak self] in self?.openTool($0) })
        popover.toggle(content, below: button)
        if popover.isShown {
            store.refresh(opening: true)
            usage?.record(.opened(.popover))
        }
    }

    // MARK: Actions

    @objc private func openMain() { popover.close(); windows.show(.overview); store.refresh(opening: true); usage?.record(.opened(.window)) }
    @objc private func openSettings() { popover.close(); windows.show(.settings) }
    @objc private func openConnect() { popover.close(); windows.show(.connect) }
    @objc private func refresh() { store.refreshNow() }

    private func openAlert(_ events: [AlertEvent]) { open(dashboard.screen(for: events)) }
    private func openTool(_ id: String) { open(.tool(id)) }
    /// A tool may have been removed since the notification came. The window then shows the overview.
    private func openNotice(_ target: String) { open(target.isEmpty ? .overview : .tool(target)) }

    private func open(_ screen: Screen) {
        popover.close()
        windows.show(screen)
        store.refresh(opening: true)
    }

    // MARK: Main menu

    private func mainMenu() -> NSMenu {
        let bar = NSMenu()
        func menu(_ title: String, _ build: (NSMenu) -> Void) {
            let sub = NSMenu(title: title), entry = NSMenuItem()
            build(sub)
            entry.submenu = sub
            bar.addItem(entry)
        }
        menu(appName) {
            $0.addItem(withTitle: "About " + appName, action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
            $0.addItem(.separator())
            add("Settings…", #selector(openSettings), ",", to: $0)
            $0.addItem(.separator())
            $0.addItem(withTitle: "Hide " + appName, action: #selector(NSApplication.hide), keyEquivalent: "h")
            $0.addItem(withTitle: "Quit " + appName, action: #selector(NSApplication.terminate), keyEquivalent: "q")
        }
        menu("File") {
            add("Open window", #selector(openMain), "0", to: $0)
            add("Connect a tool…", #selector(openConnect), "n", to: $0)
            add("Refresh", #selector(refresh), "r", to: $0)
            $0.addItem(.separator())
            $0.addItem(withTitle: "Close", action: #selector(NSWindow.performClose), keyEquivalent: "w")
        }
        menu("Edit") {
            $0.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
            $0.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
            $0.addItem(.separator())
            $0.addItem(withTitle: "Cut", action: #selector(NSText.cut), keyEquivalent: "x")
            $0.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
            $0.addItem(withTitle: "Paste", action: #selector(NSText.paste), keyEquivalent: "v")
            $0.addItem(withTitle: "Select all", action: #selector(NSText.selectAll), keyEquivalent: "a")
        }
        menu("Window") {
            $0.addItem(withTitle: "Minimise", action: #selector(NSWindow.performMiniaturize), keyEquivalent: "m")
            $0.addItem(withTitle: "Zoom", action: #selector(NSWindow.performZoom), keyEquivalent: "")
            NSApp.windowsMenu = $0
        }
        return bar
    }

    private func add(_ title: String, _ action: Selector, _ key: String = "", to menu: NSMenu) {
        let entry = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
        entry.target = self
    }
}
