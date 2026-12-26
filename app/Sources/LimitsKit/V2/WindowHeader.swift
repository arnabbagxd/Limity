import SwiftUI

/// How much is left, and if it will last. The same shape as the top of a tool's page. Figma: "Header".
struct WindowHeader: View {
    let dashboard: Dashboard

    var body: some View {
        let untold = !dashboard.prefs.toldAboutUsage, first = !dashboard.prefs.introduced
        VStack(spacing: 0) {
            // One at a time
            if untold { usageNotice } else if first { introduction }
            let text = dashboard.note ?? dashboard.headline
            VStack(alignment: .leading, spacing: 4) {
                Text(text.0).font(Theme.title).foregroundStyle(Theme.primary).lineLimit(2).accessibilityAddTraits(.isHeader)
                Text(text.1).font(Theme.body).foregroundStyle(Theme.secondary).lineLimit(2)
            }
            .monospacedDigit().fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: untold || first ? 20 : 8, leading: 24, bottom: 24, trailing: 24))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(WindowDragArea())
    }

    /// Only until "Got it" is clicked. Figma: "Welcome line".
    private var introduction: some View {
        line(dashboard.numberInMenuBar ? "The cat in your menu bar shows this number too"
             : "The cat in your menu bar ducks lower as your limits run down", "Click it any time to see what’s left") {
            Button("Got it") { dashboard.prefs.introduced = true }
        }
    }

    /// For people who had the app before it shared usage. Nothing is sent until they answer. Figma: "Usage notice".
    private var usageNotice: some View {
        line(appName + " now shares anonymous usage, to help make it better",
             "Which features and tools people use. Your readings and chats are never sent") {
            Button("Turn off") { dashboard.prefs.shareUsage = false; dashboard.prefs.toldAboutUsage = true }
            Button("OK") { dashboard.prefs.toldAboutUsage = true }
        }
    }

    private func line(_ title: String, _ detail: String, @ViewBuilder buttons: () -> some View) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.bodyMedium).foregroundStyle(Theme.primary)
                Text(detail).font(Theme.meta).foregroundStyle(Theme.secondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 8) { buttons() }.buttonStyle(ShellButton()).fixedSize()
        }
        .padding(.horizontal, 24).padding(.vertical, 10).frame(minHeight: 60)
        .background(Theme.raised)
        .overlay(alignment: .top) { Hairline() }.overlay(alignment: .bottom) { Hairline() }
    }
}

extension Dashboard {
    /// The number in the header is also beside the cat
    var numberInMenuBar: Bool { prefs.mode != .one && prefs.showCat && prefs.showPercent && (share ?? 0) > 0 }

    /// Said in place of the number: no tools, nothing read, everything old
    var note: (String, String)? { handOnly ?? Words.note(tools, filter: filter, now: now) }

    /// "Claude may run out Thursday morning"
    var subline: String { Words.subline(tools, filter: filter, now: now) }

    /// Both lines, about whatever the menu bar shows: the lowest tool, the average or one tool
    var headline: (String, String) {
        switch prefs.mode {
        case .average: return (total, subline)
        case .lowest:
            guard let lowest = lowestTool else { return (total, subline) }
            return Words.headline(tools, lead: lowest, chosen: false, now: now)
        case .one:
            guard let one = oneTool else { return (total, subline) }
            // Never another tool's number in place of one that can't be read
            guard one.counts, one.left(now) != nil else { return ("No reading for " + one.name, subline) }
            return Words.headline(tools, lead: one, chosen: true, now: now)
        }
    }

    /// "61% left across your 6 AI tools", when the menu bar shows the average
    var total: String {
        let tools = tools, read = tools.filter { weekly($0) != nil }.count
        let left = (averageShare.map(WindowWords.percent) ?? "–") + " left "
        if tools.count == 1 { return left + "on " + tools[0].name }
        return left + (read == 1 ? "on " : "across ") + (read == tools.count ? "" : "\(read) of ") + "your \(tools.count) AI tools"
    }
}
