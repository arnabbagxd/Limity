import AppKit
import SwiftUI

/// The shortcut in Settings: not set, listening, set, or already used by something else.
struct ShortcutRow: View {
    let prefs: Prefs
    /// Starts to listen for a shortcut in every app. False when it is taken.
    var use: (Shortcut?) -> Bool = { HotKey.shared.use($0) }
    @State private var monitor: Any?
    @State var taken: Shortcut?

    private var listening: Bool { monitor != nil }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Shortcut")
                if let taken, !listening { WarningLine("\(taken.text) is already used on this Mac. Try another") } else {
                    Text(listening ? "Press the keys now. Use Control, Option or Command" : "Opens and closes the pop-up from any app")
                        .font(Theme.meta).foregroundStyle(Theme.secondary)
                }
            }.accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if listening { Button("Cancel", action: stop).buttonStyle(ShellButton()) }
            else if let shortcut = prefs.shortcut, taken == nil {
                Text(shortcut.text).font(Theme.bodyMedium).accessibilityLabel(shortcut.spoken)
                Button("Remove") { _ = use(nil); prefs.shortcut = nil }.buttonStyle(ShellButton()).accessibilityLabel("Remove shortcut")
            } else { Button("Set shortcut", action: listen).buttonStyle(ShellButton()) }
        }
        .padding(.horizontal, 24).frame(height: 52)
        .onDisappear(perform: stop)
    }

    private func listen() {
        taken = nil
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown]) { event in
            // A click ends it, and still does what it was meant for. The Cancel button does the same.
            guard event.type == .keyDown else { DispatchQueue.main.async { stop() }; return event }
            if event.keyCode == 53, event.modifierFlags.isDisjoint(with: Shortcut.used) { stop(); return nil }
            // A key alone is ignored, so the row keeps asking for Control, Option or Command.
            guard let shortcut = Shortcut(event) else { return nil }
            stop()
            if use(shortcut) { prefs.shortcut = shortcut } else { taken = shortcut; AccessibilityNotification.Announcement("\(shortcut.spoken) is already used").post() }
            return nil
        }
    }

    private func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}

/// A line that needs attention. Not orange, which only means a low limit.
struct WarningLine: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        HStack(spacing: 4) {
            WindowIcon(kind: .warning, size: 14)
            Text(text).font(Theme.metaMedium)
        }.foregroundStyle(Theme.primary)
    }
}
