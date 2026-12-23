import AppKit
import SwiftUI
import Testing
import WebKit
@testable import LimitsKit

@MainActor private final class Seen { var scheme: ColorScheme? }
private struct SchemeProbe: View {
    let seen: Seen
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        Color.clear.frame(width: 320, height: 200).onChange(of: scheme, initial: true) { _, new in seen.scheme = new }
    }
}

/// The look belongs to the whole app, so this runs inside the serialized suite.
extension PopoverStage {
@Suite(.serialized) @MainActor struct LookTests {
    /// The real window, sign-in window, alert and pop-up change while open. The menu bar item doesn't.
    @Test func everythingOpenChangesAtOnce() async throws {
        _ = NSApplication.shared
        let before = NSApp.appearance
        let item = NSStatusBar.system.statusItem(withLength: 40)
        let button = try #require(item.button), panel = MenuPanel(), seen = Seen()
        button.image = Cat.image(share: 0.6)
        let dashboard = Dashboard.demo(prefs: Prefs(ForgetfulDefaults.make())), prefs = dashboard.prefs
        let window = ShellWindows(ShellModel(dashboard)).make()
        let alert = AlertPanel(prefs: prefs, screen: { nil }, open: { _ in }).make()
        let blank = URL(string: "about:blank")!
        let signIn = SignIn(page: blank, start: blank, check: {}, dismissed: {})
        defer {
            signIn.close(); panel.close(); window.close(); alert.close()
            NSStatusBar.system.removeStatusItem(item)
            NSApp.appearance = before
        }
        let web = try #require(NSApp.windows.first { $0.contentView is WKWebView && $0.styleMask.contains(.titled) && $0.isVisible })
        panel.show(SchemeProbe(seen: seen), below: button)
        let popup = try #require(NSApp.windows.first { $0.title == appName && $0.level == .popUpMenu && $0.isVisible })
        func name(_ look: NSAppearance) -> NSAppearance.Name? { look.bestMatch(from: [.aqua, .darkAqua]) }
        func settle(_ done: () -> Bool) async throws {
            for _ in 0..<80 where !done() { try await Task.sleep(for: .milliseconds(25)) }
        }

        Look.follow(prefs)
        #expect(NSApp.appearance == nil)
        // A new item takes a moment to learn how the menu bar looks.
        try await Task.sleep(for: .seconds(1))
        let system = name(NSApp.effectiveAppearance), bar = button.effectiveAppearance.name
        func background() -> CGFloat {
            var light: CGFloat = 0
            window.effectiveAppearance.performAsCurrentDrawingAppearance {
                light = window.backgroundColor.usingColorSpace(.sRGB)?.redComponent ?? -1
            }
            return light
        }
        for (look, expected) in [(Look.dark, NSAppearance.Name.darkAqua), (.light, .aqua), (.dark, .darkAqua)] {
            prefs.look = look
            let scheme: ColorScheme = look == .dark ? .dark : .light
            try await settle { NSApp.appearance?.name == expected && seen.scheme == scheme }
            #expect(NSApp.appearance?.name == expected)
            for open in [window, web, alert, popup] { #expect(name(open.effectiveAppearance) == expected, "\(open.title)") }
            #expect(seen.scheme == scheme, "the open pop-up redraws")
            #expect(look == .dark ? background() < 0.2 : background() > 0.9)
            #expect(button.effectiveAppearance.name == bar, "the menu bar item keeps the menu bar's look")
            #expect(button.image?.isTemplate == true)
        }
        prefs.look = .mac
        try await settle { NSApp.appearance == nil }
        #expect(NSApp.appearance == nil)
        for open in [window, web, alert, popup] { #expect(open.appearance == nil && name(open.effectiveAppearance) == system) }
        #expect(button.effectiveAppearance.name == bar)
    }
}
}
