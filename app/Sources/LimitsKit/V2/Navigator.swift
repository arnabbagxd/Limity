import Observation
import SwiftUI

/// Every place in the one window. The sidebar and the menu bar only ever change this.
enum Screen: Hashable, Sendable {
    case welcome, overview, connect, settings
    /// A tool's own page, by `ToolRow.id` or `HandTool.id`
    case tool(String)
    /// The form for a tool Limity can't read. With an id, it edits that tool.
    case addTool(String?)
    /// The same form, filled in for a tool whose sign-in failed
    case track(Service)
}

@MainActor @Observable final class Navigator {
    private(set) var screen: Screen
    init(_ screen: Screen = .overview) { self.screen = screen }
    func go(_ screen: Screen) { self.screen = screen }
}

/// The 52 point bar at the top of every page. It lines up with the window buttons and drags the window.
struct PageBar<Actions: View>: View {
    let title: String
    var back: (() -> Void)?
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(spacing: 12) {
            if let back { Button("Back", action: back).buttonStyle(ShellButton()) }
            Text(title).font(Theme.heading).foregroundStyle(Theme.primary).lineLimit(1).accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            actions
        }
        .padding(.leading, 24).padding(.trailing, 12).frame(height: 52)
        .background(WindowDragArea())
    }
}

extension PageBar where Actions == EmptyView {
    init(title: String, back: (() -> Void)? = nil) { self.init(title: title, back: back) { EmptyView() } }
}
