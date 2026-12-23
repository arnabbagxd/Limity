import AppKit
import SwiftUI

/// The pop-up under the menu bar cat, built the way Apple's own Wi-Fi and Sound panels look: a plain panel made of the
/// Mac's glass, right under the menu bar, with no arrow. NSPopover adds a heavier background that can't be turned off.
@MainActor final class MenuPanel: NSObject, NSWindowDelegate {
    nonisolated static let radius: CGFloat = 16
    private nonisolated static let gap: CGFloat = 5, edge: CGFloat = 8, margin: CGFloat = 28

    private final class Panel: NSPanel {
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ sender: Any?) { close() }
    }

    /// Holds the glass and its content at exactly the size of the content, with room around it for the shadow.
    /// It sets both frames itself. Letting the window, the glass and the content resize each other left them out of step.
    private final class Stage: NSView {
        let glass: NSView, content: NSView
        private let shade = CALayer(), hole = CAShapeLayer()
        var size = CGSize.zero { didSet { if size != oldValue { arrange() } } }
        override var isFlipped: Bool { true }

        init(glass: NSView, content: NSView) {
            self.glass = glass; self.content = content
            super.init(frame: .zero)
            wantsLayer = true
            shade.shadowOpacity = 0.3; shade.shadowRadius = 14; shade.shadowOffset = CGSize(width: 0, height: 5)
            hole.fillRule = .evenOdd
            shade.mask = hole
            layer?.addSublayer(shade)
            addSubview(glass)
        }
        required init?(coder: NSCoder) { nil }

        override func setFrameSize(_ newSize: NSSize) { super.setFrameSize(newSize); arrange() }

        private func arrange() {
            CATransaction.begin(); CATransaction.setDisableActions(true)
            let frame = NSRect(x: MenuPanel.margin, y: MenuPanel.gap, width: size.width, height: size.height)
            glass.frame = frame
            content.frame = NSRect(origin: .zero, size: size)
            glass.layoutSubtreeIfNeeded()
            // The shadow is cut out under the glass, so the glass shows only what is behind the window.
            let shape = CGPath(roundedRect: frame, cornerWidth: MenuPanel.radius, cornerHeight: MenuPanel.radius, transform: nil)
            shade.frame = bounds; hole.frame = bounds
            shade.shadowPath = shape
            let outside = CGMutablePath()
            outside.addRect(bounds); outside.addPath(shape)
            hole.path = outside
            CATransaction.commit()
        }

        override func hitTest(_ point: NSPoint) -> NSView? {
            glass.frame.contains(convert(point, from: superview)) ? super.hitTest(point) : nil
        }
    }

    private var panel: Panel?
    private var stage: Stage?
    private weak var button: NSStatusBarButton?
    private var monitors: [Any] = []

    var isShown: Bool { panel != nil }
    /// When something outside the panel last closed it, in seconds since the Mac started
    private var closedOutside = -Double.infinity
    /// Where the glass is on the screen
    var frame: NSRect? {
        guard let panel, let stage else { return nil }
        return panel.convertToScreen(stage.convert(stage.glass.frame, to: nil))
    }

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
        hosting.sizingOptions = []
        hosting.safeAreaRegions = []
        let panel = Panel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                          backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false // the window shadow has square corners behind glass
        panel.level = .popUpMenu
        panel.collectionBehavior = [.transient, .ignoresCycle, .fullScreenAuxiliary, .moveToActiveSpace]
        panel.animationBehavior = .none
        panel.hidesOnDeactivate = false
        panel.title = appName
        let stage = Stage(glass: Self.glass(around: hosting), content: hosting)
        panel.contentView = stage
        self.stage = stage
        panel.delegate = self
        self.panel = panel
        place(NSHostingView(rootView: content).fittingSize)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(nil) // nothing starts out selected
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
        view.addSubview(content)
        return view
    }

    /// Fits the glass to its content. The window only grows, so its top edge stays under the menu bar.
    private func place(_ size: CGSize) {
        guard let panel, let stage, let window = button?.window, size.width > 0, size.height > 0 else { return }
        let screen = (window.screen ?? NSScreen.main)?.visibleFrame ?? window.frame
        let glass = Self.frame(size, below: window.frame, in: screen)
        let height = max(size.height + Self.gap + Self.margin, panel.frame.height, 500)
        let frame = NSRect(x: glass.minX - Self.margin, y: glass.maxY + Self.gap - height, width: size.width + Self.margin * 2, height: height)
        if frame != panel.frame { panel.setFrame(frame, display: true) }
        stage.size = size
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
            MainActor.assumeIsolated { self?.clickedElsewhere(at: NSEvent.mouseLocation) }
        }
        // Clicks in our own windows. The cat itself closes the panel through its own action.
        let own = NSEvent.addLocalMonitorForEvents(matching: clicks) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, let window = event.window else { return }
                if window === self.panel { if self.frame?.contains(NSEvent.mouseLocation) == false { self.close() } }
                else if window !== self.button?.window, window.parent !== self.panel, window.level < .popUpMenu { self.close() }
            }
            return event
        }
        monitors = [elsewhere, own].compactMap { $0 }
    }

    /// macOS draws menu bar items in its own process, so a click on the cat also arrives here as a click elsewhere.
    /// Closing now would make the cat's action open the panel again, so that click is left to the action.
    func clickedElsewhere(at point: NSPoint) {
        if isOnButton(point) { return }
        closeFromOutside()
    }

    /// Opens the panel, or closes it if it is open. Also does nothing when the same click just closed it,
    /// which can still happen when the panel loses the keyboard first or the click was on another screen's menu bar.
    func toggle(_ content: @autoclosure () -> some View, below button: NSStatusBarButton) {
        if isShown { close(); return }
        if ProcessInfo.processInfo.systemUptime - closedOutside < 0.3 { return }
        show(content(), below: button)
    }

    private func isOnButton(_ point: NSPoint) -> Bool {
        // The top row of pixels counts as outside a rect, and that is where a pointer pushed against the edge ends up.
        button?.window?.frame.insetBy(dx: 0, dy: -1).contains(point) == true
    }

    private func closeFromOutside() {
        guard isShown else { return }
        closedOutside = ProcessInfo.processInfo.systemUptime
        close()
    }

    func windowDidResignKey(_ notification: Notification) {
        // A menu or date picker of ours can take the keyboard for a moment, so look again once that settled.
        DispatchQueue.main.async { [weak self] in
            guard let self, let panel, !panel.isKeyWindow else { return }
            if let key = NSApp.keyWindow, key.parent === panel || key.level >= .popUpMenu { return }
            if NSEvent.pressedMouseButtons != 0, isOnButton(NSEvent.mouseLocation) { return }
            closeFromOutside()
        }
    }

    func windowWillClose(_ notification: Notification) {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        button?.highlight(false)
        panel?.delegate = nil
        panel = nil
        stage = nil
    }
}
