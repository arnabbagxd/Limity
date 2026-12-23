import SwiftUI

struct AddToolPage: View {
    let shell: ShellModel
    let id: String?

    var body: some View {
        AddToolView(dashboard: shell.dashboard, editing: shell.dashboard.prefs.byHand.first { $0.id == id }, page: true,
                    done: finish, cancel: { shell.navigator.go(id.map(Screen.tool) ?? .connect) })
            // The form keeps what was typed, so another tool needs a new one.
            .id(id)
    }

    private func finish() {
        // A tool typed in by hand is enough to be done with the first launch.
        if !shell.dashboard.isDemo { shell.dashboard.prefs.welcomed = true }
        shell.navigator.go(id.map(Screen.tool) ?? .overview)
    }
}
