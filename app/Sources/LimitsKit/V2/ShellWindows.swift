import AppKit
import SwiftUI

/// The app's three windows. The app is in the Dock only while one of its windows is open.
@MainActor final class ShellWindows: NSObject, NSWindowDelegate {
    enum Kind: CaseIterable { case main, settings, connect }

    private let dashboard: Dashboard
    private let shell: ShellModel
    private var open: [Kind: NSWindow] = [:]
    var connectClosed: () -> Void = {}

    init(_ shell: ShellModel) {
        self.shell = shell
        dashboard = shell.dashboard
        super.init()
        // Sign-in windows count too, so watch every titled window rather than only ours.
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.willCloseNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(windowsChanged), name: name, object: nil)
        }
    }

    func show(_ kind: Kind) {
        let window = open[kind] ?? make(kind)
        open[kind] = window
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close(_ kind: Kind) { open[kind]?.close() }

    func make(_ kind: Kind) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 820),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(Theme.window)
        window.delegate = self
        let visible = (NSScreen.main?.visibleFrame.height ?? 900) - 40
        let title: String
        switch kind {
        case .main:
            title = appName
            // An empty toolbar makes the title bar 52 points high, so the window buttons line up with ours.
            window.toolbar = NSToolbar()
            window.toolbarStyle = .unified
            window.titleVisibility = .hidden
            window.styleMask.insert(.resizable)
            let ideal = host(MainWindow(dashboard: dashboard, openSettings: { [weak self] in self?.show(.settings) },
                            openConnect: { [weak self] in self?.show(.connect) },
                            onSignIn: { [dashboard] in dashboard.store.signIn($0) }), in: window)
            window.setContentSize(NSSize(width: 800, height: min(max(ideal, 480), visible)))
            window.contentMinSize = NSSize(width: 640, height: 360)
            window.center()
            if !dashboard.isDemo { window.setFrameAutosaveName("Main") }
        case .settings:
            title = "Settings"
            window.styleMask.insert(.resizable)
            host(SettingsView(dashboard: dashboard, shell: shell).padding(.top, 1), in: window, safeArea: true)
            window.setContentSize(NSSize(width: 520, height: min(720, visible)))
            window.contentMinSize = NSSize(width: 520, height: 320)
            window.contentMaxSize = NSSize(width: 520, height: 2000)
            window.center()
        case .connect:
            title = "Connect tools"
            window.titleVisibility = .hidden
            let controller = NSHostingController(rootView: ConnectView(dashboard: dashboard, shell: shell) { [weak self] in
                self?.close(.connect)
            })
            controller.safeAreaRegions = []
            controller.sizingOptions = [.preferredContentSize]
            window.contentViewController = controller
            window.setContentSize(controller.view.fittingSize)
            window.center()
        }
        window.title = title
        // The main window says so at the bottom of the list, where it has the name at the top.
        if dashboard.isDemo, kind != .main { tag(window) }
        return window
    }

    /// Returns the height the content would like.
    @discardableResult private func host(_ view: some View, in window: NSWindow, safeArea: Bool = false) -> CGFloat {
        let hosting = NSHostingView(rootView: view)
        let height = hosting.fittingSize.height
        hosting.sizingOptions = []
        hosting.safeAreaRegions = safeArea ? .all : []
        window.contentView = hosting
        return height
    }

    private func tag(_ window: NSWindow) {
        let hosting = NSHostingView(rootView: Text("Sample data").font(Theme.meta).foregroundStyle(Theme.secondary)
            .fixedSize().padding(.leading, 4).frame(height: 52)
            // A toolbar makes AppKit place this 7 points below the window buttons
            .offset(y: window.toolbar == nil ? 0 : -7))
        hosting.safeAreaRegions = []
        hosting.frame.size = hosting.fittingSize
        let accessory = NSTitlebarAccessoryViewController()
        accessory.view = hosting
        accessory.layoutAttribute = .leading
        window.addTitlebarAccessoryViewController(accessory)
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
        guard let window = notification.object as? NSWindow, let kind = open.first(where: { $0.value === window })?.key
        else { return }
        open[kind] = nil
        if kind == .connect { connectClosed() }
    }
}
