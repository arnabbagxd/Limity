import AppKit
import SwiftUI

/// The app's one window. The app is in the Dock only while it, or a sign-in window, is open.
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
    }

    /// Opens the window at a page. Without one, an open window stays where it is.
    func show(_ screen: Screen? = nil) {
        if let screen { shell.navigator.go(screen) } else if window == nil { shell.navigator.go(.overview) }
        let window = window ?? make()
        self.window = window
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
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
        let closing = note.name == NSWindow.willCloseNotification ? changed : nil
        let any = NSApp.windows.contains {
            $0 !== closing && $0.styleMask.contains(.titled) && !($0 is NSPanel) && ($0.isVisible || $0.isMiniaturized)
        }
        let policy: NSApplication.ActivationPolicy = any ? .regular : .accessory
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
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
        .onChange(of: navigator.screen) { old, _ in if old == .welcome { shell.dashboard.prefs.welcomed = true } }
    }

    @ViewBuilder private func page(_ screen: Screen) -> some View {
        switch screen {
        case .welcome: WelcomePage(shell: shell)
        case .overview: MainWindow(dashboard: shell.dashboard, navigator: shell.navigator)
        case .connect: ConnectPage(shell: shell)
        case .settings: SettingsPage(shell: shell)
        // A new identity for each tool, so nothing typed or opened carries over to the next.
        case .tool(let id): ToolPage(shell: shell, id: id).id(screen)
        case .addTool(let id): AddToolPage(shell: shell, id: id).id(screen)
        }
    }
}

extension Dashboard {
    /// Where a click on an alert leads: the tool's own page, or the overview when it is about several.
    func screen(for events: [AlertEvent]) -> Screen {
        let names = Set(events.map(\.tool))
        guard names.count == 1, let name = names.first,
              let row = tools.first(where: { $0.name == name }) ?? tools.first(where: { $0.service.short == name }) else { return .overview }
        return .tool(row.id)
    }
}
