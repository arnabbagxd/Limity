import AppKit
import Network
import SwiftUI

@MainActor public func runLimits() {
    let app = NSApplication.shared
    let delegate = App(arguments: CommandLine.arguments)
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}

@MainActor final class App: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let demo: Bool
    private let opensWindow: Bool, showsAlerts: Bool
    let dashboard: Dashboard
    private let shell: ShellModel
    let windows: ShellWindows
    private let alerts: Alerts
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private lazy var panel = AlertPanel(prefs: dashboard.prefs, screen: { [weak self] in self?.item.button?.window?.screen },
                                        open: { [weak self] in self?.openMain() })
    private let monitor = NWPathMonitor()
    private var displayAsleep = false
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
            dashboard = Dashboard.demo(prefs: Prefs(ForgetfulDefaults.make()))
            dashboard.store.locked = true
            // Shows "online" without looking at the network. The store is locked, so nothing is checked.
            dashboard.store.connectivity(true)
            let connections = Connections(ForgetfulDefaults.make())
            for tool in dashboard.tools { connections.add(tool.service) }
            shell = ShellModel(dashboard, connections: connections)
            alerts = Alerts(ForgetfulDefaults.make())
        } else {
            dashboard = Dashboard(store: Store(), prefs: Prefs(), history: History())
            shell = ShellModel(dashboard, connections: Connections())
            alerts = Alerts()
        }
        windows = ShellWindows(shell)
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        item.button?.imagePosition = .imageLeading
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        NSApp.mainMenu = mainMenu()
        shell.openConnect = { [windows] in windows.show(.connect) }
        windows.connectClosed = { [weak self] in self?.connectClosed() }
        store.asked = { [weak self] in self?.cat.smileBriefly() }
        drawItem()
        drawDockIcon()
        if !demo { goLive() }
        if !demo && !dashboard.prefs.welcomed { windows.show(.connect) }
        else if opensWindow { windows.show(.main) }
        // Sample data only: open the pop-up without a click, to check how it looks on a real desktop.
        if demo, CommandLine.arguments.contains("--popover") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.togglePopover() }
        }
        if showsAlerts { panel.show(Array(dashboard.sampleAlerts().prefix(AlertDeck.most))) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        openMain()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Everything that touches the outside world. Never runs for sample data.
    private func goLive() {
        let connections = shell.connections, connector = shell.connector
        store.included = { connections.contains($0) }
        store.onResult = { [weak self] service, result in
            connector.finished(service, result)
            self?.settle()
        }
        // Claude and ChatGPT have no web page here, so their "Sign in" buttons go through the browser route.
        store.onSignIn = { [weak self] service in
            self?.openConnect()
            connector.connect(service)
        }
        shell.readLogin()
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
        repeating(600) { $0.timedRefresh(all: false) }
        repeating(3600) { $0.timedRefresh(all: true) }
        // Limits expire and "updated" times age between checks.
        repeating(60) { $0.store.now = Date() }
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
            let prefs = dashboard.prefs
            let choices = Alerts.Choices(low: prefs.alertLow, back: prefs.alertBack, bank: prefs.alertBank, signOut: prefs.alertSignOut)
            panel.show(alerts.review(dashboard.tools, choices, now: dashboard.now))
        }
    }

    // MARK: The one menu bar item

    private func drawItem() {
        withObservationTracking {
            let status = MenuBarStatus(dashboard)
            guard let button = item.button else { return }
            drawCat(dashboard.share, visible: status.showsCat)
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

    private func drawCat(_ share: Double?, visible: Bool) {
        catVisible = visible
        cat.enabled = visible && dashboard.prefs.catMoves
        cat.update(share: share)
        item.button?.image = visible ? catFrame : nil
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
        add("Refresh", #selector(refresh), to: menu)
        add("Settings", #selector(openSettings), to: menu)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit " + appName, action: #selector(NSApplication.terminate), keyEquivalent: "")
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.maxY + 6), in: button)
    }

    private func togglePopover() {
        if popover.isShown { popover.close(); return }
        guard let button = item.button else { return }
        store.refresh(opening: true)
        let height = (button.window?.screen?.visibleFrame.height ?? 800) - 40
        let content = PopoverView(dashboard: dashboard, maxHeight: min(PopoverView.tallest, height), openWindow: { [weak self] in
            self?.openMain()
        }, openSettings: { [weak self] in self?.openSettings() }, onSignIn: { [weak self] in
            self?.popover.close()
            self?.store.signIn($0)
        }, openConnect: { [weak self] in self?.openConnect() })
        let controller = NSHostingController(rootView: content)
        controller.sizingOptions = [.preferredContentSize]
        popover.contentViewController = controller
        popover.contentSize = controller.view.fittingSize
        NSApp.activate(ignoringOtherApps: true)
        // No pointer. AppKit has no public switch for it, so skip it quietly if a future macOS drops this one.
        if popover.responds(to: Selector(("setShouldHideAnchor:"))) { popover.setValue(true, forKey: "shouldHideAnchor") }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func popoverShouldClose(_ popover: NSPopover) -> Bool {
        NSApp.currentEvent?.window != item.button?.window
    }

    func popoverDidClose(_ notification: Notification) { popover.contentViewController = nil }

    // MARK: Actions

    @objc private func openMain() { popover.close(); windows.show(.main); store.refresh(opening: true) }
    @objc private func openSettings() { popover.close(); windows.show(.settings) }
    @objc private func openConnect() { popover.close(); windows.show(.connect) }
    @objc private func refresh() { store.refreshNow() }

    private func connectClosed() {
        guard !demo, !dashboard.prefs.welcomed else { return }
        dashboard.prefs.welcomed = true
        if !shell.connections.services.isEmpty { windows.show(.main) }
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
