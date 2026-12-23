import SwiftUI

/// The answer first. The cat sits on the edge of the list below, in the text color. Figma: "Header" and "Header cat".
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
                Text(welcome ? "The cat in your menu bar warns you before one runs out" : dashboard.subline)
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
        .padding(EdgeInsets(top: 8, leading: 24, bottom: 12, trailing: 24 + WindowCat.width + 20))
        .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .top)
        .background(WindowDragArea())
    }
}

/// Place it so its bottom touches the first line of the list.
struct WindowCat: View {
    static let width: CGFloat = 104
    let dashboard: Dashboard
    var body: some View {
        CatDrawing(mood: dashboard.prefs.introduced ? dashboard.mood : .happy, scale: 1.04, top: 24, fur: Theme.primary, eyes: Theme.window)
            .frame(width: Self.width, height: 77)
            .allowsHitTesting(false)
    }
}

/// The cat and the app's name beside the window buttons, so the cat in the menu bar is easy to recognize.
struct WindowName: View {
    var body: some View {
        HStack(spacing: 6) {
            Image(nsImage: Cat.image(share: 1)).renderingMode(.template)
            Text(appName).font(Theme.bodyMedium)
        }
        .foregroundStyle(Theme.primary).fixedSize()
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore).accessibilityLabel(appName)
    }
}

extension Dashboard {
    /// "61% left across your 6 AI tools", the same number as beside the cat in the menu bar
    var total: String {
        let tools = tools
        guard prefs.mode == .average, let share else { return tools.count == 1 ? "Your AI tool" : "Your AI tools" }
        let percent = "\(Int((share * 100).rounded()))% left"
        if tools.count == 1 { return percent + " on " + tools[0].name }
        let all = tools.allSatisfy { $0.counts && $0.left(now) != nil }
        return percent + " across your " + (all ? "\(tools.count) " : "") + "AI tools"
    }

    /// How the cat in the header feels about the limits on screen
    var mood: CatMood {
        let ready = rows.filter { $0.counts && $0.window(filter, now) != nil }
        if ready.isEmpty { return .asleep }
        if ready.contains(where: { !$0.empty(filter, now).isEmpty }) { return .sad }
        let worry = ready.contains { row in
            if case .runsOut = row.outlook(filter, now) { return true }
            return row.window(filter, now)?.low == true
        }
        return worry ? .worried : .happy
    }
}
