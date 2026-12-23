import SwiftUI

/// The answer first. Figma: "Header".
struct WindowHeader: View {
    static let height: CGFloat = 94
    let dashboard: Dashboard

    var body: some View {
        let welcome = !dashboard.prefs.introduced
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(welcome ? "Welcome to \(appName)" : dashboard.total).font(Theme.metaMedium).foregroundStyle(Theme.secondary)
                Text(welcome ? "See what’s left on all your AI tools" : dashboard.headline)
                    .font(Theme.title).foregroundStyle(Theme.primary).lineLimit(2).accessibilityAddTraits(.isHeader)
                Text(welcome ? "The cat in your menu bar ducks lower as your limits run down" : dashboard.subline)
                    .font(Theme.body).foregroundStyle(Theme.secondary).lineLimit(2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            if welcome {
                Button { dashboard.prefs.introduced = true } label: {
                    Text("Got it").font(Theme.bodyMedium).foregroundStyle(Theme.actionText).fixedSize()
                        .padding(.horizontal, 14).frame(height: 28)
                        .background(Theme.action, in: RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
        }
        .padding(EdgeInsets(top: 8, leading: 24, bottom: 12, trailing: 24))
        .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .top)
        .background(WindowDragArea())
    }
}

extension Dashboard {
    /// "61% left across your 6 AI tools", the same number as beside the cat in the menu bar
    var total: String {
        let tools = tools
        guard prefs.mode == .average, let share else { return tools.count == 1 ? "Your AI tool" : "Your AI tools" }
        let percent = "\(Int((share * 100).rounded()))% left"
        if tools.count == 1 { return percent + " on " + tools[0].name }
        let read = tools.filter { $0.counts && $0.left(now) != nil }.count
        guard read < tools.count else { return percent + " across your \(read) AI tools" }
        return percent + (read == 1 ? " on the 1 AI tool" : " across the \(read) AI tools") + " with a number"
    }
}
