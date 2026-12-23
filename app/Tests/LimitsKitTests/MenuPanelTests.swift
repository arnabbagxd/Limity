import AppKit
import SwiftUI
import Testing
@testable import LimitsKit

@MainActor @Observable private final class PanelContent { var height: CGFloat = 200 }
private struct PanelSample: View {
    let content: PanelContent
    var body: some View { Color.clear.frame(width: 320, height: content.height) }
}

@Suite struct MenuPanelTests {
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

    /// A real panel under a real menu bar item: it fits its content, follows size changes and closes on Escape.
    @MainActor @Test func opensGrowsAndCloses() async throws {
        let item = NSStatusBar.system.statusItem(withLength: 40)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let button = try #require(item.button), content = PanelContent(), panel = MenuPanel()
        panel.show(PanelSample(content: content), below: button)
        let window = try #require(NSApp.windows.first { $0.title == appName && $0.level == .popUpMenu && $0.isVisible })
        #expect(window.frame.size == CGSize(width: 320, height: 200))
        let top = window.frame.maxY
        content.height = 300
        for _ in 0..<40 where window.frame.height != 300 { try await Task.sleep(for: .milliseconds(25)) }
        #expect(window.frame.height == 300)
        #expect(window.frame.maxY == top)
        #expect(panel.isShown)
        window.cancelOperation(nil)
        #expect(!panel.isShown)
        #expect(!window.isVisible)
    }
}
