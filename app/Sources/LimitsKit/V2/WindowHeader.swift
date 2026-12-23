import SwiftUI

/// One number. The rows below say which tools are low or may run out. Figma: "Header".
struct WindowHeader: View {
    let dashboard: Dashboard

    var body: some View {
        let first = !dashboard.prefs.introduced
        VStack(spacing: 0) {
            if first { introduction }
            Group {
                if let note = dashboard.note {
                    VStack(alignment: .leading, spacing: 4) {
                        title(note.0)
                        detail(note.1).lineLimit(2)
                    }
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        title(dashboard.total.left)
                        detail(dashboard.total.tools).lineLimit(1)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(EdgeInsets(top: first ? 20 : 8, leading: 24, bottom: 16, trailing: 24))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(WindowDragArea())
    }

    private func title(_ text: String) -> some View {
        Text(text).font(Theme.title).monospacedDigit().foregroundStyle(Theme.primary).lineLimit(2).accessibilityAddTraits(.isHeader)
    }

    private func detail(_ text: String) -> some View { Text(text).font(Theme.body).foregroundStyle(Theme.secondary) }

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
    /// The number in the header is also beside the cat
    var numberInMenuBar: Bool { prefs.mode == .average && prefs.showCat && prefs.showPercent && share != nil }

    /// Said in place of the number: no tools, nothing read, everything old
    var note: (String, String)? { handOnly ?? Words.note(tools, filter: filter, now: now) }

    /// "61% left" and "across 6 tools", the same average as in the sidebar
    var total: (left: String, tools: String) {
        let tools = tools, read = tools.filter { weekly($0) != nil }.count
        let left = (sidebarOverview.share.map(WindowWords.percent) ?? "–") + " left"
        if tools.count == 1 { return (left, "on " + tools[0].name) }
        return (left, read == tools.count ? "across \(read) tools" : "\(read == 1 ? "on" : "across") \(read) of \(tools.count) tools")
    }
}
