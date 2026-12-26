import AppKit
import SwiftUI

/// The app's one window. The app is in the Dock while it, or a sign-in window, is open or minimized, unless turned off.
@MainActor final class ShellWindows: NSObject, NSWindowDelegate {
    static let ideal = NSSize(width: 1008, height: 860), least = NSSize(width: 780, height: 480)

    private let shell: ShellModel
    /// Where the size and place are remembered. Nil for sample data.
    private let frameName: String?
    private(set) var window: NSWindow?

    init(_ shell: ShellModel, frameName: String? = nil) {
        self.shell = shell
        self.frameName = frameName ?? (shell.dashboard.isDemo ? nil : "Window")
        super.init()
        // Sign-in windows count too, so watch every titled window rather than only ours.
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.willCloseNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(windowsChanged), name: name, object: nil)
        }
        watchDock()
    }

    /// Opens the window at a page. Without one, an open window stays where it is.
    func show(_ screen: Screen? = nil) {
        if let screen { shell.navigator.go(screen) } else if window == nil { shell.navigator.go(.overview) }
        let window = window ?? make()
        self.window = window
        setPolicy(open: true)
        NSApp.activate(ignoringOtherApps: true)
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
    }

    func close() { window?.close() }

    func make() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.ideal),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = appName
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.backgroundColor = NSColor(Theme.window)
        window.delegate = self
        // An empty toolbar makes the title bar 52 points high, so the window buttons line up with ours.
        window.toolbar = NSToolbar()
        window.toolbarStyle = .unified
        let hosting = NSHostingView(rootView: ShellRoot(shell: shell))
        hosting.sizingOptions = []
        hosting.safeAreaRegions = []
        window.contentView = hosting
        let room = NSScreen.main?.visibleFrame.size ?? Self.ideal
        window.contentMinSize = Self.least
        window.setContentSize(NSSize(width: max(Self.least.width, min(Self.ideal.width, room.width - 40)),
                                     height: max(Self.least.height, min(Self.ideal.height, room.height - 40))))
        window.center()
        if let frameName {
            window.setFrameUsingName(frameName)
            window.setFrameAutosaveName(frameName)
        }
        return window
    }

    @objc private func windowsChanged(_ note: Notification) {
        guard let changed = note.object as? NSWindow, changed.styleMask.contains(.titled) else { return }
        let closing = note.name == NSWindow.willCloseNotification ? changed : nil, open = anyOpen(except: closing)
        guard !setPolicy(open: open), closing != nil, !open, NSApp.isActive else { return }
        // Leaving the Dock gives the keyboard back to the app used before. Without the Dock, ask for that.
        NSApp.hide(nil)
        NSApp.unhideWithoutActivation()
    }

    private func anyOpen(except closing: NSWindow? = nil) -> Bool {
        NSApp.windows.contains {
            $0 !== closing && $0.styleMask.contains(.titled) && !($0 is NSPanel) && ($0.isVisible || $0.isMiniaturized)
        }
    }

    /// Returns whether anything changed.
    @discardableResult private func setPolicy(open: Bool) -> Bool {
        let policy: NSApplication.ActivationPolicy = open && shell.dashboard.prefs.showInDock ? .regular : .accessory
        guard NSApp.activationPolicy() != policy, NSApp.setActivationPolicy(policy) else { return false }
        // A new Dock tile starts with the bundle's icon and ignores a color set before it was there, so set it again.
        if policy == .regular { NSApp.applicationIconImage = DockIcon.image(shell.dashboard.prefs.catColor) }
        return true
    }

    private func watchDock() {
        withObservationTracking { _ = shell.dashboard.prefs.showInDock } onChange: { [weak self] in
            Task { @MainActor in
                self?.watchDock()
                self?.dockChanged()
            }
        }
    }

    /// Leaving the Dock can make macOS hide the app's windows, so bring the one in use back.
    private func dockChanged() {
        let front = NSApp.keyWindow
        guard setPolicy(open: anyOpen()), let front else { return }
        func bringBack() {
            NSApp.activate(ignoringOtherApps: true)
            front.makeKeyAndOrderFront(nil)
        }
        bringBack()
        // macOS can take the focus away again a moment later, more than once.
        Task {
            for _ in 1...4 {
                try? await Task.sleep(for: .milliseconds(200))
                if !(NSApp.isActive && front.isKeyWindow), front.isVisible { bringBack() }
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard let window, notification.object as? NSWindow === window else { return }
        // Two windows can't share a name, and the next one may open before this one is gone.
        if let frameName { window.saveFrame(usingName: frameName); window.setFrameAutosaveName("") }
        self.window = nil
        shell.dashboard.prefs.welcomed = true
    }
}

/// The sidebar and the page it points at.
struct ShellRoot: View {
    let shell: ShellModel

    var body: some View {
        let navigator = shell.navigator, known = shell.dashboard.has(navigator.screen)
        HStack(spacing: 0) {
            Sidebar(dashboard: shell.dashboard, navigator: navigator)
            Theme.hairline.frame(width: 1).accessibilityHidden(true)
            page(known ? navigator.screen : .overview).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .background(Theme.window)
        .onChange(of: known, initial: true) { _, known in if !known { navigator.go(.overview) } }
        .onChange(of: navigator.screen) { _, screen in
            // Someone still connecting a first tool sees what to do next.
            switch screen {
            case .welcome, .connect, .addTool, .track: break
            case .overview, .settings, .tool: shell.dashboard.prefs.welcomed = true
            }
        }
    }

    @ViewBuilder private func page(_ screen: Screen) -> some View {
        switch screen {
        case .welcome: WelcomePage(shell: shell)
        case .overview: MainWindow(dashboard: shell.dashboard, navigator: shell.navigator, notices: shell.notices)
        case .connect: ConnectPage(shell: shell)
        case .settings: SettingsPage(shell: shell)
        // A new identity for each tool, so nothing typed or opened carries over to the next.
        case .tool(let id): ToolPage(shell: shell, id: id).id(screen)
        case .addTool(let id): AddToolPage(shell: shell, id: id).id(screen)
        case .track(let service): AddToolPage(shell: shell, id: nil, service: service).id(screen)
        }
    }
}

extension Dashboard {
    /// Where a click on an alert leads: the tool's own page, or the overview when it is about several.
    func screen(for events: [AlertEvent]) -> Screen {
        if let id = events.first?.hand, events.allSatisfy({ $0.hand == id }) { return .tool(id) }
        let names = Set(events.map(\.tool))
        guard names.count == 1, events.allSatisfy({ $0.hand == nil }), let name = names.first,
              let row = tools.first(where: { $0.name == name }) ?? tools.first(where: { $0.title == name }) else { return .overview }
        return .tool(row.id)
    }
}
