import AppKit
import SwiftUI

/// The pop-up under the menu bar cat, built the way Apple's own Wi-Fi and Sound panels look: a plain panel made of the
/// Mac's glass, right under the menu bar, with no arrow. NSPopover adds a heavier background that can't be turned off.
@MainActor final class MenuPanel: NSObject, NSWindowDelegate {
    nonisolated static let radius: CGFloat = 16
    private nonisolated static let gap: CGFloat = 5, edge: CGFloat = 8

    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { close() }
    }

    private var panel: Panel?
    private weak var button: NSStatusBarButton?
    private var monitors: [Any] = []

    var isShown: Bool { panel != nil }

    /// Tallest pop-up that fits below the button.
    static func room(below button: NSStatusBarButton) -> CGFloat {
        guard let window = button.window, let screen = window.screen else { return 760 }
        return window.frame.minY - gap - screen.visibleFrame.minY - edge
    }

    func show(_ content: some View, below button: NSStatusBarButton) {
        close()
        self.button = button
        let hosting = NSHostingView(rootView: AnyView(content.onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] in
            self?.place($0)
        }))
        hosting.sizingOptions = [.intrinsicContentSize]
        hosting.safeAreaRegions = []
        let size = hosting.fittingSize
        let panel = Panel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary, .moveToActiveSpace]
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.title = appName
        panel.contentView = Self.glass(around: hosting)
        panel.delegate = self
        self.panel = panel
        place(size)
        panel.makeKeyAndOrderFront(nil)
        // The button clears its own highlight when the click ends, so set it after that.
        DispatchQueue.main.async { [weak self] in if self?.isShown == true { button.highlight(true) } }
        watchClicks()
    }

    func close() { panel?.close() }

    /// macOS 26 and later have the real glass. Older ones get the material their menus use.
    private static func glass(around content: NSView) -> NSView {
        if #available(macOS 26, *) {
            let view = NSGlassEffectView()
            view.style = .regular
            view.cornerRadius = radius
            view.contentView = content
            return view
        }
        let view = NSVisualEffectView()
        view.material = .menu
        view.blendingMode = .behindWindow
        view.state = .active
        let side = radius * 2 + 1
        let mask = NSImage(size: NSSize(width: side, height: side), flipped: false) {
            NSBezierPath(roundedRect: $0, xRadius: radius, yRadius: radius).fill()
            return true
        }
        mask.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        mask.resizingMode = .stretch
        view.maskImage = mask
        content.frame = view.bounds
        content.autoresizingMask = [.width, .height]
        view.addSubview(content)
        return view
    }

    /// Keeps the top edge under the menu bar while the content grows or shrinks.
    private func place(_ size: CGSize) {
        guard let panel, let window = button?.window, size.width > 0, size.height > 0 else { return }
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
        let frame = Self.frame(size, below: window.frame, in: screen)
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
    }

    /// Starts at the item's left edge like a menu, and moves left when the screen ends.
    nonisolated static func frame(_ size: CGSize, below item: NSRect, in screen: NSRect) -> NSRect {
        let x = max(screen.minX + edge, min(item.minX, screen.maxX - edge - size.width))
        return NSRect(x: x.rounded(), y: (item.minY - gap - size.height).rounded(), width: size.width, height: size.height)
    }

    // MARK: Closing

    private func watchClicks() {
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        let elsewhere = NSEvent.addGlobalMonitorForEvents(matching: clicks) { [weak self] _ in
            MainActor.assumeIsolated { self?.close() }
        }
        // Clicks in our own windows. The cat itself closes the panel through its own action.
        let own = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, let window = event.window else { return }
                if window !== self.panel, window !== self.button?.window, window.parent !== self.panel, window.level < .popUpMenu { self.close() }
            }
            return event
        }
        monitors = [elsewhere, own].compactMap { $0 }
    }

    func windowDidResignKey(_ notification: Notification) {
        // A menu or date picker of ours can take the keyboard for a moment, so look again once that settled.
        DispatchQueue.main.async { [weak self] in
            guard let self, let panel, !panel.isKeyWindow else { return }
            if let key = NSApp.keyWindow, key.parent === panel || key.level >= .popUpMenu { return }
            if NSApp.currentEvent?.window === button?.window, NSEvent.pressedMouseButtons != 0 { return }
            close()
        }
    }

    func windowWillClose(_ notification: Notification) {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        button?.highlight(false)
        panel?.delegate = nil
        panel = nil
    }
}
