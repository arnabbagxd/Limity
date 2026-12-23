import SwiftUI

extension Window {
    /// Beside a number a month is "Month", as in the form.
    var tagged: Window { name == HandTool.Period.month.limitName ? (try? Window("Month", remaining, resetsAt)) ?? self : self }
}

/// One tool tracked by hand, in the columns of the main window.
struct HandRow: View {
    let tool: HandTool
    let columns: WindowColumns
    let now: Date
    /// "61% average", which leaves this tool out
    var average: String?
    let update: () -> Void

    var body: some View {
        let window = tool.window(now), outside = HandWords.outside(average), short = tool.period == .hours || tool.period == .day
        HStack(spacing: 0) {
            HStack(spacing: 10) {
                LibraryMark(tool: tool.tool, name: tool.name)
                VStack(alignment: .leading, spacing: 2) {
                    Text(tool.name).font(Theme.bodyMedium).foregroundStyle(Theme.primary)
                    if !columns.compact { Text("Entered by you").font(Theme.meta).foregroundStyle(Theme.muted) }
                }.lineLimit(1)
            }
            .padding(.trailing, 12).frame(width: columns.tool, alignment: .leading).help(tool.name)
            if columns.showsShort { figure(short ? window : nil, tag: columns.filter == .all, column: columns.short) }
            if columns.showsLong { figure(short ? nil : window, tag: false, column: columns.long) }
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(window == nil ? "Needs updating" : columns.compact ? compactNote : HandWords.age(tool, now: now))
                        .font(Theme.bodyMedium).foregroundStyle(Theme.primary)
                    if columns.detail, let detail = window == nil ? HandWords.passed(tool, now: now) : outside {
                        Text(detail).font(Theme.meta).foregroundStyle(Theme.secondary)
                    }
                }.lineLimit(1).help(window == nil ? HandWords.passed(tool, now: now) : HandWords.age(tool, now: now))
                Spacer(minLength: 0)
                Button("Update", action: update).buttonStyle(ShellButton()).fixedSize()
            }
        }
        .monospacedDigit()
        .padding(.horizontal, 24).frame(height: columns.height)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore).accessibilityLabel([HandWords.sentence(tool, now: now), outside.map { "n" + $0.dropFirst() }].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(.isButton).accessibilityAction(.default, update)
        .accessibilityHint("Opens the form to change it")
    }

    /// The small list has no room for a limit's name, and a month or a balance would pass for "this week".
    private var compactNote: String {
        tool.period == .month || tool.period == .never ? tool.period.limitName + ", by you" : "Entered by you"
    }

    private func figure(_ window: Window?, tag: Bool, column: CGFloat) -> some View {
        WindowLimit(window: window?.tagged, tag: tag, column: column, columns: columns, now: now, dimmed: false,
                    note: tool.period == .never ? HandWords.reset(tool, now: now) : nil)
    }
}

/// One tool tracked by hand, in the menu bar popover.
struct HandPopoverRow: View {
    let tool: HandTool
    let now: Date
    var hovered = false
    var lifted = false
    var focused = false
    let update: () -> Void

    var body: some View {
        let window = tool.window(now)
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                LibraryMark(tool: tool.tool, name: tool.name, color: Glass.primary)
                VStack(alignment: .leading, spacing: 0) {
                    Text(tool.name).font(Theme.bodyMedium).foregroundStyle(Glass.primary).frame(height: 18)
                    Text(window == nil ? "Has reset, needs a new number" : HandWords.age(tool, now: now)).font(Theme.meta).monospacedDigit()
                        .foregroundStyle(Glass.secondary).frame(height: 16)
                }.lineLimit(1).minimumScaleFactor(0.9)
                Spacer(minLength: 0)
                if let window {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(window.percent).font(Theme.bodyMedium).monospacedDigit().frame(height: 18)
                            .foregroundStyle(window.low ? Theme.lowText : Glass.primary)
                        Text(tool.period == .never ? "Balance" : tool.period.rawValue).font(Theme.meta).foregroundStyle(Glass.secondary).frame(height: 16)
                    }.frame(width: 46, alignment: .leading)
                }
            }
            .accessibilityElement(children: .ignore).accessibilityLabel(HandWords.sentence(tool, now: now))
            Button("Update", action: update).buttonStyle(PopoverButtonStyle()).fixedSize().accessibilityLabel("Update \(tool.name)")
        }
        .padding(.horizontal, 12).frame(width: PopoverView.width, height: PopoverView.rowHeight)
        .modifier(PopoverRowState(hovered: hovered, lifted: lifted, focused: focused))
        .overlay(alignment: .leading) { if hovered || lifted { PopoverGrip().padding(.leading, 3) } }
        .overlay(alignment: .bottom) { if !lifted { GlassLine() } }
        .contentShape(Rectangle())
        .help(HandWords.sentence(tool, now: now))
    }
}

/// Hover and keyboard focus, the same as on the rows of tools the app reads.
private struct PopoverRowState: ViewModifier {
    let hovered: Bool
    var lifted = false
    let focused: Bool
    func body(content: Content) -> some View {
        content.background {
            if lifted {
                RoundedRectangle(cornerRadius: 8).fill(Theme.glassLifted).padding(.horizontal, 2)
                    .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
            } else if hovered { GlassHover() }
            if focused { RoundedRectangle(cornerRadius: 6).strokeBorder(Glass.secondary, lineWidth: 2).padding(2) }
        }
    }
}

/// The last row of the popover's list. It stays under every filter.
struct PopoverAddRow: View {
    static let height: CGFloat = 32
    var hovered = false
    var focused = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                WindowIcon(kind: .plus).frame(width: 20)
                Text("Add a tool").font(Theme.body)
                Spacer(minLength: 0)
            }
            .foregroundStyle(Glass.secondary)
            .padding(.horizontal, 12).frame(width: PopoverView.width, height: Self.height)
            .modifier(PopoverRowState(hovered: hovered, focused: focused))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("Add a tool")
    }
}

/// The two numbers that change, without leaving the popover.
struct HandPopoverForm: View {
    let name: String
    let save: (HandTool) -> Void, cancel: () -> Void
    private let now: Date
    @State private var draft: HandDraft
    @FocusState private var focused: Bool
    @Environment(\.openURL) private var openURL

    init(tool: HandTool, now: Date, save: @escaping (HandTool) -> Void, cancel: @escaping () -> Void) {
        name = tool.name; self.now = now; self.save = save; self.cancel = cancel
        _draft = State(initialValue: HandDraft(tool, now: now))
    }

    var body: some View {
        let ready = draft.tool(at: now)
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Update \(name)").font(Theme.bodyMedium).foregroundStyle(Glass.primary).lineLimit(1).frame(height: 18)
                    .accessibilityAddTraits(.isHeader)
                Text(draft.problem(at: now) ?? "Copy these from its usage page").font(Theme.meta).foregroundStyle(Glass.secondary).frame(height: 16)
            }
            line("Left right now") {
                TextField("Left right now, percent", text: $draft.left, prompt: Text("80%"))
                    .textFieldStyle(.plain).font(Theme.body).focused($focused).onSubmit(submit)
                    .padding(.horizontal, 8).frame(width: 176, height: 24)
                    .background(Glass.control, in: RoundedRectangle(cornerRadius: 6))
            }
            if draft.period != .never {
                line("Next reset") {
                    HandDateField(date: $draft.reset, now: now, inset: 8, radius: 6).font(Theme.body).foregroundStyle(Glass.primary)
                        .frame(width: 176, height: 24)
                        .background(Glass.control, in: RoundedRectangle(cornerRadius: 6))
                }
            }
            HStack(spacing: 8) {
                if let link = HandDraft.url(draft.usagePage) {
                    Button("Open usage page") { openURL(link) }.buttonStyle(.plain).font(Theme.metaMedium).foregroundStyle(Glass.secondary)
                }
                Spacer(minLength: 0)
                Button("Cancel", action: cancel).buttonStyle(PopoverButtonStyle())
                Button("Save", action: submit).buttonStyle(PopoverButtonStyle()).disabled(ready == nil).keyboardShortcut(.defaultAction)
            }
        }
        .padding(12).frame(width: PopoverView.width)
        .onAppear { focused = true }
        .onExitCommand(perform: cancel)
    }

    private func line(_ label: String, @ViewBuilder _ control: () -> some View) -> some View {
        HStack(spacing: 8) {
            Text(label).font(Theme.body).foregroundStyle(Glass.primary).accessibilityHidden(true)
            Spacer(minLength: 0)
            control()
        }
    }

    private func submit() { if let tool = draft.tool(at: now) { save(tool) } }
}
