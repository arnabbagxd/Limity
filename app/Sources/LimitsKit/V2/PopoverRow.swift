import SwiftUI

/// One tool, 40 pt high. Gestures and menus are added by the list.
struct PopoverRow: View {
    let row: ToolRow
    let now: Date
    var filter = LimitFilter.all
    var hovered = false
    var lifted = false
    var focused = false
    var separator = true
    var canRetry = true
    var act: (PopoverText.Action) -> Void = { _ in }

    var body: some View {
        let text = PopoverText(row: row, now: now, filter: filter)
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                tool(text)
                if text.action == nil {
                    ForEach(Array(text.windows.enumerated()), id: \.offset) { figure($1, dimmed: text.dimmed) }
                }
            }
            .frame(maxHeight: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text.spoken)
            .accessibilityAddTraits(.isButton)
            if let action = text.action { button(action) }
        }
        .padding(.horizontal, 12)
        .frame(width: PopoverView.width, height: PopoverView.rowHeight)
        .background { background }
        .overlay(alignment: .leading) { if hovered || lifted { PopoverGrip().padding(.leading, 3) } }
        .overlay(alignment: .bottom) {
            if separator && !lifted { GlassLine() }
        }
        .contentShape(Rectangle())
        .help(text.help)
    }

    private func tool(_ text: PopoverText) -> some View {
        let line = text.line
        return HStack(spacing: 8) {
            ToolMark(service: row.service)
            VStack(alignment: .leading, spacing: 0) {
                Text(row.name).font(Theme.bodyMedium).foregroundStyle(Glass.primary).frame(height: 18)
                Text(line.text).font(Theme.meta).monospacedDigit()
                    .foregroundStyle(line.warns ? Theme.lowText : Glass.secondary).frame(height: 16)
            }.lineLimit(1)
        }.padding(.trailing, 4).frame(maxWidth: .infinity, alignment: .leading)
    }

    private func figure(_ window: Window?, dimmed: Bool) -> some View {
        Group {
            if let window, !window.expired(now) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(window.percent).font(Theme.bodyMedium).monospacedDigit().frame(height: 18)
                        .foregroundStyle(dimmed ? Glass.secondary : window.low ? Theme.lowText : Glass.primary)
                    LevelBar(share: window.remaining.share, dimmed: dimmed).frame(width: 40)
                }
            } else {
                Text("–").font(Theme.body).foregroundStyle(Glass.secondary)
            }
        }.frame(width: PopoverView.columnWidth, alignment: .leading)
    }

    private func button(_ action: PopoverText.Action) -> some View {
        let signIn = action == .signIn
        return Button(signIn ? "Sign in" : "Retry") { act(action) }
            .buttonStyle(PopoverButtonStyle())
            .disabled(!signIn && !canRetry)
            .help(signIn ? row.service.loginMessage ?? "Sign in to \(row.name)" : "Check \(row.name) again")
            .accessibilityLabel(signIn ? "Sign in to \(row.name)" : "Retry \(row.name)")
    }

    @ViewBuilder private var background: some View {
        if lifted {
            RoundedRectangle(cornerRadius: 8).fill(Theme.glassLifted).padding(.horizontal, 2)
                .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
        } else if hovered { GlassHover() }
        if focused { RoundedRectangle(cornerRadius: 6).strokeBorder(Glass.secondary, lineWidth: 2).padding(2) }
    }
}

/// The filled secondary button.
struct PopoverButtonStyle: ButtonStyle {
    /// The one main button, filled with the text color
    var strong = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Theme.bodyMedium).foregroundStyle(strong ? Theme.actionText : enabled ? Glass.primary : Glass.muted)
            .padding(.horizontal, strong ? 14 : 12).frame(height: strong ? 28 : 24)
            .background(Capsule().fill(strong ? Theme.action.opacity(configuration.isPressed ? 0.8 : 1) : configuration.isPressed ? Glass.pressed : Glass.control))
            .contentShape(Rectangle())
    }
}

/// Six dots that say the row can be dragged.
struct PopoverGrip: View {
    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<2, id: \.self) { _ in
                VStack(spacing: 2) { ForEach(0..<3, id: \.self) { _ in Circle().frame(width: 2, height: 2) } }
            }
        }.foregroundStyle(Glass.muted).accessibilityHidden(true)
    }
}

/// All, Hourly, Daily and Weekly in four equal parts.
struct PopoverFilter: View {
    @Binding var filter: LimitFilter
    @FocusState private var focused: LimitFilter?
    /// The outline is only for people using the keyboard.
    @State private var keyboard = false
    var body: some View {
        HStack(spacing: 2) {
            ForEach(LimitFilter.allCases, id: \.self) { item in
                let selected = item == filter
                Button { filter = item } label: {
                    Text(item.rawValue).font(Theme.bodyMedium).foregroundStyle(selected ? Glass.primary : Glass.secondary)
                        .frame(maxWidth: .infinity).frame(height: 20)
                        .background { if selected { Capsule().fill(Theme.glassSelected) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .focusEffectDisabled().focused($focused, equals: item)
                .overlay { if keyboard && focused == item { Capsule().strokeBorder(Glass.secondary, lineWidth: 2) } }
                .accessibilityLabel(item == .all ? "All limits" : "\(item.rawValue) limits")
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Capsule().fill(Glass.control))
        .onChange(of: focused) { keyboard = NSApp.currentEvent?.type == .keyDown }
        .accessibilityElement(children: .contain).accessibilityLabel("Filter")
    }
}
