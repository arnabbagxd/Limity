import AppKit
import SwiftUI
import Testing
@testable import LimitsKit

@MainActor @Observable private final class PanelContent { var height: CGFloat = 200 }
private struct PanelSample: View {
    let content: PanelContent
    var body: some View { Color.clear.frame(width: 320, height: content.height) }
}

/// One at a time: opening a panel closes the one before it.
/// Inside the serialized suite, because the clicks and key windows of the other tests close the panel.
extension PopoverStage {
@Suite(.serialized) @MainActor struct MenuPanelTests {
    let screen = NSRect(x: 0, y: 0, width: 1440, height: 870), size = CGSize(width: 320, height: 412)

    @Test func startsAtTheItemRightUnderTheMenuBar() {
        let frame = MenuPanel.frame(size, below: NSRect(x: 600, y: 876, width: 60, height: 24), in: screen)
        #expect(frame.minX == 600)
        #expect(frame.maxY == 871)
        #expect(frame.size == size)
    }

    @Test func staysOnScreen() {
        #expect(MenuPanel.frame(size, below: NSRect(x: 1400, y: 876, width: 60, height: 24), in: screen).maxX == 1432)
        #expect(MenuPanel.frame(size, below: NSRect(x: -20, y: 876, width: 60, height: 24), in: screen).minX == 8)
    }

    /// macOS moves a new menu bar item to its place a moment later, on a busy Mac well after it is made.
    private func placed(_ item: NSStatusItem) async throws {
        var last = item.button?.window?.frame, still = 0
        for _ in 0..<200 where still < 20 {
            try await Task.sleep(for: .milliseconds(25))
            let frame = item.button?.window?.frame
            still = frame == last ? still + 1 : 0
            last = frame
        }
    }

    /// A real panel under a real menu bar item: it fits its content, follows size changes and closes on Escape.
    @Test func opensGrowsAndCloses() async throws {
        let item = NSStatusBar.system.statusItem(withLength: 40)
        defer { NSStatusBar.system.removeStatusItem(item) }
        try await placed(item)
        let button = try #require(item.button), content = PanelContent(), panel = MenuPanel()
        panel.show(PanelSample(content: content), below: button)
        let window = try #require(NSApp.windows.first { $0.title == appName && $0.level == .popUpMenu && $0.isVisible })
        #expect(panel.frame?.size == CGSize(width: 320, height: 200))
        let top = panel.frame?.maxY
        content.height = 300
        for _ in 0..<40 where panel.frame?.height != 300 { try await Task.sleep(for: .milliseconds(25)) }
        #expect(panel.frame?.height == 300)
        #expect(panel.frame?.maxY == top)
        #expect(panel.isShown)
        window.cancelOperation(nil)
        #expect(!panel.isShown)
        #expect(!window.isVisible)
    }

    /// The first click on the cat opens the panel, the second closes it, and the third opens it again.
    @Test func catOpensAndCloses() async throws {
        let item = NSStatusBar.system.statusItem(withLength: 40)
        defer { NSStatusBar.system.removeStatusItem(item) }
        try await placed(item)
        let button = try #require(item.button), panel = MenuPanel(), sample = PanelSample(content: PanelContent())
        defer { panel.close() }
        let bar = try #require(button.window).frame, cat = NSPoint(x: bar.midX, y: bar.midY)
        panel.toggle(sample, below: button)
        #expect(panel.isShown)
        // macOS reports the click as one elsewhere, then runs the cat's action.
        panel.clickedElsewhere(at: cat)
        #expect(panel.isShown)
        panel.toggle(sample, below: button)
        #expect(!panel.isShown)
        panel.toggle(sample, below: button)
        #expect(panel.isShown)
        // Closed first by the same click: the action must not open it again.
        panel.clickedElsewhere(at: NSPoint(x: bar.midX, y: bar.minY - 5000))
        #expect(!panel.isShown)
        panel.toggle(sample, below: button)
        #expect(!panel.isShown)
        try await Task.sleep(for: .milliseconds(350))
        panel.toggle(sample, below: button)
        #expect(panel.isShown)
    }

    private func board(_ rows: [ToolRow]) -> Dashboard {
        let scratch = FileManager.default.temporaryDirectory.appending(path: "limity-size-" + UUID().uuidString)
        let store = Store(file: scratch.appending(path: "status.json"))
        store.now = Dashboard.demoNow
        return Dashboard(store: store, prefs: .scratch(), history: History(file: scratch.appending(path: "history.json")), demo: rows)
    }

    /// The real pop-up in the real panel: whatever tab is picked, the panel is exactly as tall as its content.
    @Test(arguments: [2, 6]) func fitsEveryTab(count: Int) async throws {
        // With two tools, nothing has a daily limit.
        let demo = board(count == 2 ? Dashboard.demo().tools.filter { [.claude, .codex].contains($0.service) } : Dashboard.demo().tools)
        let item = NSStatusBar.system.statusItem(withLength: 40)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let button = try #require(item.button), panel = MenuPanel()
        func content() -> PopoverView {
            PopoverView(dashboard: demo, maxHeight: 460, openWindow: {}, openSettings: {}, onSignIn: { _ in }, openConnect: {})
        }
        panel.show(content(), below: button)
        defer { panel.close() }
        for filter in [LimitFilter.all, .daily, .hourly, .weekly, .daily, .all] {
            demo.filter = filter
            try await Task.sleep(for: .milliseconds(400))
            let wanted = NSHostingView(rootView: content()).fittingSize
            #expect(panel.frame?.size == wanted, "\(filter)")
        }
    }
}
}
