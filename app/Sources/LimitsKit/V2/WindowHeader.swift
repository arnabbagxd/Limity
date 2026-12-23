import SwiftUI

/// The answer first. Figma: "Header".
struct WindowHeader: View {
    static let height: CGFloat = 94
    let dashboard: Dashboard

    var body: some View {
        let first = !dashboard.prefs.introduced
        VStack(spacing: 0) {
            if first { introduction }
            VStack(alignment: .leading, spacing: 4) {
                Text(dashboard.total).font(Theme.metaMedium).foregroundStyle(Theme.secondary)
                Text(dashboard.headline)
                    .font(Theme.title).foregroundStyle(Theme.primary).lineLimit(2).accessibilityAddTraits(.isHeader)
                Text(dashboard.subline).font(Theme.body).foregroundStyle(Theme.secondary).lineLimit(2)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: first ? 20 : 8, leading: 24, bottom: 12, trailing: 24))
            .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .topLeading)
        }
        .background(WindowDragArea())
    }

    /// Only until "Got it" is clicked. Figma: "Welcome line".
    private var introduction: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(dashboard.numberInMenuBar ? "The cat in your menu bar shows this number too"
                     : "The cat in your menu bar ducks lower as your limits run down")
                    .font(Theme.bodyMedium).foregroundStyle(Theme.primary)
                Text("Click it any time to see what’s left").font(Theme.meta).foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button { dashboard.prefs.introduced = true } label: {
                Text("Got it").font(Theme.bodyMedium).foregroundStyle(Theme.primary).fixedSize()
                    .padding(.horizontal, 14).frame(height: 28)
                    .background(Theme.control, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 24).frame(minHeight: 60)
        .background(Theme.raised)
        .overlay(alignment: .top) { Hairline() }.overlay(alignment: .bottom) { Hairline() }
    }
}

extension Dashboard {
    /// The number above the headline is also beside the cat
    var numberInMenuBar: Bool { prefs.mode == .average && prefs.showCat && prefs.showPercent && share != nil }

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
