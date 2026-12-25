import AppKit
import SwiftUI

/// "A new version is available", and then the steps to finish. Figma: "11 Updates".
struct UpdateCard: View {
    static let width: CGFloat = 440
    let updates: Updates
    var color = CatColor.orange
    var close: () -> Void = {}
    var visit: (URL) -> Void = { NSWorkspace.shared.open($0) }
    var quit: () -> Void = { NSApp.terminate(nil) }
    @State private var copied = false
    @FocusState private var onMain: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if let release = updates.release {
                header(release)
                if finishing { steps } else if updates.installs, updates.step != .offer {
                    if updates.step == .downloading { progress }
                } else {
                    if !release.notes.isEmpty { news(release.notes) }
                    if updates.homebrew { command }
                }
                buttons(release)
            }
        }
        .foregroundStyle(Theme.primary).font(Theme.body)
        .padding(24).frame(width: Self.width).fixedSize(horizontal: false, vertical: true)
        .background(Theme.window, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.lineStrong, lineWidth: 1))
    }

    private var finishing: Bool { if case .finish = updates.step { true } else { false } }

    private func header(_ release: Release) -> some View {
        HStack(spacing: 16) {
            AppIconArt(size: 56, background: color.color)
            VStack(alignment: .leading, spacing: 4) {
                Text(title(release))
                    .font(Theme.heading).accessibilityAddTraits(.isHeader)
                Text(detail).foregroundStyle(Theme.secondary)
            }
        }
    }

    private func title(_ release: Release) -> String {
        let name = "\(appName) \(release.version)"
        return switch updates.step {
        case .finish: "Finish updating to \(name)"
        case .ready: "\(name) is ready"
        case .downloading where updates.installs: "Updating to \(name)"
        case .failed where updates.installs: "Couldn’t install \(name)"
        default: "\(name) is available"
        }
    }

    private var detail: String {
        switch updates.step {
        case .ready: "\(appName) closes, then opens again by itself"
        case .downloading where updates.installs: Self.amount(updates.downloaded)
        case .failed where updates.installs: "You still have \(updates.current ?? "the old version")" + (updates.offline ? ". You may be offline" : "")
        case .offer: "You have \(updates.current ?? "")"
        case .downloading: "Downloading the installer"
        case .failed: "Couldn’t download it. You may be offline"
        case .finish: "The installer is downloaded and open"
        }
    }

    static func amount(_ downloaded: UpdateLink.Downloaded?) -> String {
        guard let downloaded, downloaded.total > 0 else { return "Downloading" }
        let total = max(1, Int((Double(downloaded.total) / 1_000_000).rounded()))
        return "Downloading, \(min(total, Int(downloaded.bytes / 1_000_000))) of \(total) MB"
    }

    private var progress: some View {
        let share = updates.downloaded.map { min(1, Double($0.bytes) / Double(max(1, $0.total))) } ?? 0
        return GeometryReader { space in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                if share > 0 { Capsule().fill(Theme.primary).frame(width: max(4, space.size.width * share)) }
            }
        }
        .frame(height: 4)
        .accessibilityElement().accessibilityLabel("Download").accessibilityValue("\(Int(share * 100))%")
    }

    private func news(_ notes: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("What’s new").font(Theme.metaMedium).foregroundStyle(Theme.muted)
            ForEach(notes, id: \.self) { line("•", $0, lines: 2) }
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 8) {
                line("1", "Quit \(appName) with the button below")
                line("2", "In the installer window, drag \(appName) to Applications and choose Replace")
                line("3", "Open \(appName) from Applications")
            }
            Text("If macOS blocks it, go to System Settings → Privacy & Security and click Open Anyway")
                .foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func line(_ mark: String, _ text: String, lines: Int? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(mark).foregroundStyle(Theme.muted).frame(width: 10, alignment: .leading).accessibilityHidden(mark == "•")
            Text(text).lineLimit(lines).fixedSize(horizontal: false, vertical: true)
        }.accessibilityElement(children: .combine)
    }

    private var command: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Run this command to update \(appName) with Homebrew").foregroundStyle(Theme.secondary)
            HStack(spacing: 8) {
                Text(Homebrew.command).textSelection(.enabled)
                Spacer(minLength: 0)
                Button(action: copy) {
                    Group {
                        if copied { CheckMark().stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)) }
                        else { CopyMark().stroke(style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round)) }
                    }
                    .foregroundStyle(Theme.secondary).frame(width: 16, height: 16)
                    .frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain).padding(.trailing, -6)
                .accessibilityLabel(copied ? "Copied" : "Copy command").help(copied ? "Copied" : "Copy command")
            }
            .padding(.horizontal, 12).frame(height: 34)
            .background(Theme.control, in: RoundedRectangle(cornerRadius: 8))
        }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Homebrew.command, forType: .string)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }

    private func buttons(_ release: Release) -> some View {
        HStack(spacing: 8) {
            if updates.installs, updates.step == .downloading {
                Spacer(minLength: 0)
                Button("Cancel") { updates.cancel() }.buttonStyle(ShellButton()).keyboardShortcut(.cancelAction)
            } else {
                Button(finishing ? "Show installer" : updates.installs && updates.step == .failed ? "Download it yourself" : "All changes") {
                    if finishing { updates.showInstaller() } else { visit(release.page) }
                }
                .buttonStyle(.plain).font(Theme.bodyMedium).foregroundStyle(Theme.secondary)
                .frame(height: 28).contentShape(Rectangle())
                Spacer(minLength: 0)
                Button("Later", action: close).buttonStyle(ShellButton()).keyboardShortcut(.cancelAction)
                main.keyboardShortcut(.defaultAction).focused($onMain)
            }
        }
        .onAppear { onMain = true }
        .onChange(of: updates.step) { onMain = true }
    }

    @ViewBuilder private var main: some View {
        if updates.homebrew {
            Button("Run in Terminal") { if updates.runHomebrew() { close() } }.buttonStyle(ShellButton(strong: true))
        } else {
            switch updates.step {
            case .ready: Button("Restart \(appName)") { if updates.restart() { quit() } }.buttonStyle(ShellButton(strong: true))
            case .finish: Button("Quit \(appName)", action: quit).buttonStyle(ShellButton(strong: true))
            case .downloading: Button("Downloading") {}.buttonStyle(ShellButton(strong: true)).disabled(true).opacity(0.5)
            case .offer, .failed:
                Button(updates.step == .failed ? "Try again" : "Update") { Task { await updates.update() } }
                    .buttonStyle(ShellButton(strong: true))
            }
        }
    }

    /// Lucide "copy", on its 24 point grid
    private struct CopyMark: Shape {
        func path(in rect: CGRect) -> Path {
            var path = Path(roundedRect: CGRect(x: 8, y: 8, width: 14, height: 14), cornerRadius: 2)
            path.addPath(SVGPath.parse("M4 16c-1.1 0-2-.9-2-2V4c0-1.1.9-2 2-2h10c1.1 0 2 .9 2 2") ?? Path())
            return path.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
        }
    }

    private struct CheckMark: Shape {
        func path(in rect: CGRect) -> Path {
            Path { $0.addLines([CGPoint(x: 4, y: 12), CGPoint(x: 9, y: 17), CGPoint(x: 20, y: 6)]) }
                .applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
        }
    }
}

/// Shows the card in the middle of the screen.
@MainActor final class UpdateWindow {
    /// Takes the keyboard only once it is asked for or clicked. Otherwise a Return typed elsewhere could start the update.
    final class Panel: NSPanel {
        var takesKeys = false
        override var canBecomeKey: Bool { takesKeys }
        override func sendEvent(_ event: NSEvent) {
            if event.type == .leftMouseDown, !takesKeys { takesKeys = true; makeKey() }
            super.sendEvent(event)
        }
    }

    /// The first click presses the button under it, also while another app is in use.
    private final class Host: NSHostingView<UpdateCard> {
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    }

    private let updates: Updates, prefs: Prefs
    private(set) var panel: Panel?

    init(_ updates: Updates, prefs: Prefs) { self.updates = updates; self.prefs = prefs }

    /// `asked` is false when it opens by itself. Then it leaves the keyboard with the app in use, so typing can't press a button.
    func show(asked: Bool) {
        guard updates.release != nil else { return }
        let new = panel == nil, panel = panel ?? make()
        self.panel = panel
        if new { fit(panel, centered: true) }
        updates.shown()
        if asked {
            panel.takesKeys = true
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        } else { panel.orderFrontRegardless() }
        NSAccessibility.post(element: panel, notification: .announcementRequested, userInfo: [
            .announcement: "\(appName) \(updates.release?.version ?? "") is available", .priority: NSAccessibilityPriorityLevel.medium.rawValue
        ])
    }

    func close() {
        panel?.orderOut(nil)
        panel = nil
    }

    private func make() -> Panel {
        let panel = Panel(contentRect: NSRect(x: 0, y: 0, width: UpdateCard.width, height: 300),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.title = "Update " + appName
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let host = Host(rootView: UpdateCard(updates: updates, color: prefs.catColor, close: { [weak self] in self?.close() }))
        host.sizingOptions = [.intrinsicContentSize]
        panel.contentView = host
        follow(panel)
        return panel
    }

    /// The steps are taller than the news.
    private func follow(_ panel: NSPanel) {
        withObservationTracking { _ = (updates.step, updates.release) } onChange: { [weak self, weak panel] in
            Task { @MainActor in
                guard let self, let panel, self.panel === panel else { return }
                if self.updates.release == nil { return self.close() }
                self.fit(panel)
                self.follow(panel)
            }
        }
    }

    private func fit(_ panel: NSPanel, centered: Bool = false) {
        guard let host = panel.contentView else { return }
        host.layoutSubtreeIfNeeded()
        let size = host.fittingSize, old = panel.frame
        panel.setFrame(NSRect(x: old.minX, y: old.maxY - size.height, width: size.width, height: size.height), display: true)
        if centered { panel.center() }
        panel.invalidateShadow()
    }
}
