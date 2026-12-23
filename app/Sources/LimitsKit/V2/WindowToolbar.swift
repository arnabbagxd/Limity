import AppKit
import SwiftUI

struct WindowToolbar: View {
    @Bindable var dashboard: Dashboard
    var animation: Animation?
    /// Where the second column starts. The filter lines up with it.
    var column: CGFloat

    var body: some View {
        WindowToolbarLayout(column: column) {
            Text("Overview").font(Theme.heading).foregroundStyle(Theme.primary).fixedSize().accessibilityAddTraits(.isHeader)
            filters
            HStack(spacing: 4) {
                sortMenu
                WindowIconButton(icon: .refresh, label: checking ? "Checking" : "Check again") {
                    if !dashboard.isDemo { dashboard.store.refreshNow() }
                }.disabled(checking)
            }
        }
        .frame(height: 52)
        .background(WindowDragArea())
    }

    private var checking: Bool { !dashboard.store.jobs.isEmpty }

    private var filters: some View {
        HStack(spacing: 2) {
            ForEach(LimitFilter.allCases, id: \.self) { filter in
                let selected = dashboard.filter == filter
                Button { dashboard.filter = filter } label: {
                    Text(filter.rawValue).font(Theme.bodyMedium)
                        .foregroundStyle(selected ? Theme.primary : Theme.secondary)
                        .padding(.horizontal, 14).frame(height: 24)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 6).fill(Theme.selected).shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(filter == .all ? "All limits" : filter.rawValue + " limits")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Theme.control, in: RoundedRectangle(cornerRadius: 8))
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Filter")
    }

    private var sortMenu: some View {
        Menu {
            Picker("Sort by", selection: Binding(get: { dashboard.prefs.sort }, set: sort)) {
                ForEach(SortOrder.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.pickerStyle(.inline)
        } label: {
            HStack(spacing: 4) {
                Text(dashboard.prefs.sort.rawValue).font(Theme.bodyMedium)
                WindowIcon(kind: .chevron).foregroundStyle(Theme.secondary)
            }
            .foregroundStyle(Theme.primary)
            .padding(.leading, 8).padding(.trailing, 4).frame(height: 28)
            .contentShape(Rectangle())
        }
        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize()
        .accessibilityLabel("Sort by").accessibilityValue(dashboard.prefs.sort.rawValue)
        .help("Sort by")
    }

    private func sort(_ order: SortOrder) {
        // The first time, "My order" starts from what is on screen instead of jumping to A to Z.
        if order == .mine, dashboard.prefs.order.isEmpty { dashboard.prefs.order = dashboard.sorted(dashboard.tools).map(\.id) }
        withAnimation(animation) { dashboard.prefs.sort = order }
    }
}

/// Title, filter, and actions at the right. In a narrow window the filter slides left to make room.
struct WindowToolbarLayout: Layout {
    static let lead: CGFloat = 24, trail: CGFloat = 12, gap: CGFloat = 12
    let column: CGFloat

    static func filterX(width: CGFloat, title: CGFloat, filter: CGFloat, actions: CGFloat, column: CGFloat) -> CGFloat {
        max(lead + title + gap, min(column, width - trail - actions - gap - filter))
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        CGSize(width: proposal.width ?? 800, height: 52)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 3 else { return }
        let sizes = subviews.map { $0.sizeThatFits(.unspecified).width }
        let x = Self.filterX(width: bounds.width, title: sizes[0], filter: sizes[1], actions: sizes[2], column: column)
        subviews[0].place(at: CGPoint(x: bounds.minX + Self.lead, y: bounds.midY), anchor: .leading, proposal: .unspecified)
        subviews[1].place(at: CGPoint(x: bounds.minX + x, y: bounds.midY), anchor: .leading, proposal: .unspecified)
        subviews[2].place(at: CGPoint(x: bounds.maxX - Self.trail, y: bounds.midY), anchor: .trailing, proposal: .unspecified)
    }
}

struct WindowIconButton: View {
    let icon: WindowIcon.Kind
    let label: String
    let action: () -> Void
    @State private var hovering = false
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Button(action: action) {
            WindowIcon(kind: icon).foregroundStyle(hovering ? Theme.primary : Theme.secondary).opacity(enabled ? 1 : 0.4)
                .frame(width: 28, height: 28)
                .background(hovering && enabled ? Theme.control : .clear, in: RoundedRectangle(cornerRadius: 6))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .accessibilityLabel(label).help(label)
    }
}

/// The line icons of the Figma window, on its 24 pt grid.
struct WindowIcon: View {
    enum Kind { case plus, refresh, settings, chevron, warning, gauge }
    let kind: Kind
    var size: CGFloat = 16

    var body: some View {
        Drawing(kind: kind).stroke(style: StrokeStyle(lineWidth: size / 12, lineCap: .round, lineJoin: .round))
            .frame(width: size, height: size).accessibilityHidden(true)
    }

    private struct Drawing: Shape {
        /// Lucide "settings"
        static let gear = SVGPath.parse("M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z") ?? Path()
        /// Lucide "gauge"
        static let dial = SVGPath.parse("M12 14l4-4M3.34 19a10 10 0 1 1 17.32 0") ?? Path()
        let kind: Kind
        func path(in rect: CGRect) -> Path {
            var path = Path()
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
            func line(_ points: CGPoint...) { path.addLines(points) }
            switch kind {
            case .plus: line(p(5, 12), p(19, 12)); line(p(12, 5), p(12, 19))
            case .chevron: line(p(6, 9), p(12, 15), p(18, 9))
            case .gauge: path.addPath(Self.dial)
            case .settings:
                path.addPath(Self.gear)
                path.addEllipse(in: CGRect(x: 9, y: 9, width: 6, height: 6))
            case .refresh:
                path.move(to: p(3, 12))
                path.addArc(center: p(12, 12), radius: 9, startAngle: .degrees(180), endAngle: .degrees(316), clockwise: false)
                path.addLine(to: p(21, 8)); line(p(21, 3), p(21, 8), p(16, 8))
                path.move(to: p(21, 12))
                path.addArc(center: p(12, 12), radius: 9, startAngle: .degrees(0), endAngle: .degrees(136), clockwise: false)
                path.addLine(to: p(3, 16)); line(p(8, 16), p(3, 16), p(3, 21))
            case .warning:
                path.move(to: p(12, 21))
                path.addArc(tangent1End: p(23.5, 21), tangent2End: p(12, 1), radius: 2)
                path.addArc(tangent1End: p(12, 1), tangent2End: p(0.5, 21), radius: 2)
                path.addArc(tangent1End: p(0.5, 21), tangent2End: p(12, 21), radius: 2)
                path.closeSubpath()
                line(p(12, 9), p(12, 13)); line(p(12, 17), p(12.01, 17))
            }
            return path.applying(CGAffineTransform(scaleX: rect.width / 24, y: rect.height / 24))
        }
    }
}

/// Empty toolbar space moves the window, and a double click does what the person set in System Settings.
struct WindowDragArea: NSViewRepresentable {
    final class Area: NSView {
        override func mouseDown(with event: NSEvent) {
            guard event.clickCount == 2 else { window?.performDrag(with: event); return }
            switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
            case "Minimize": window?.performMiniaturize(nil)
            case "None": break
            default: window?.performZoom(nil)
            }
        }
    }
    func makeNSView(context: Context) -> Area { Area() }
    func updateNSView(_ view: Area, context: Context) {}
}
