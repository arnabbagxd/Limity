import SwiftUI

/// The page of a tool the person fills in. It never shows a forecast, because nothing is measured.
struct ToolPageHand: View {
    let shell: ShellModel
    let tool: HandTool
    @State private var updating = false
    @State private var removing = false

    var body: some View {
        let dashboard = shell.dashboard, now = dashboard.now
        VStack(spacing: 0) {
            PageBar(title: tool.name)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    if let window = tool.window(now) { details(window, dashboard, now) }
                    else { HandDueForm(tool: tool, now: now, save: dashboard.save) }
                }
            }.scrollBounceBehavior(.basedOnSize)
        }
        .confirmationDialog("Remove \(tool.name)?", isPresented: $removing) {
            Button("Remove", role: .destructive) {
                dashboard.remove(tool)
                shell.navigator.go(.overview)
            }
        } message: { Text("The numbers you entered are deleted") }
    }

    @ViewBuilder private func details(_ window: Window, _ dashboard: Dashboard, _ now: Date) -> some View {
        ToolPageHeader(text: ToolPageText(tool, now: now)) {
            Button("Update") { updating = true }.buttonStyle(ShellButton(strong: true)).fixedSize()
                .accessibilityLabel("Update \(tool.name)")
                .popover(isPresented: $updating, arrowEdge: .bottom) {
                    HandPopoverForm(tool: tool, now: now, save: { dashboard.save($0); updating = false }, cancel: { updating = false })
                }
        }
        ToolPageLimits(windows: [window], now: now, note: tool.period == .never ? HandWords.reset(tool, now: now) : nil,
                       detail: HandWords.outside(dashboard.average).map { $0 + ", because you type it in" } ?? "Entered by you")
        HandUsagePage(tool: tool)
        HandLine(title: "Name, limit and reset", detail: "Change what you filled in") {
            Button("Edit") { shell.navigator.go(.addTool(tool.id)) }.accessibilityLabel("Edit \(tool.name)")
        }
        Hairline()
        HandLine(title: "Remove \(tool.name)", detail: "Takes it off your list and deletes the numbers you entered") {
            Button("Remove") { removing = true }.accessibilityLabel("Remove \(tool.name)")
        }
        Hairline()
    }
}

/// The limit has started again, so the page asks for the new number.
private struct HandDueForm: View {
    let tool: HandTool
    let now: Date
    let save: (HandTool) -> Void
    @State private var draft: HandDraft
    @FocusState private var focused: Bool

    init(tool: HandTool, now: Date, save: @escaping (HandTool) -> Void) {
        self.tool = tool; self.now = now; self.save = save
        _draft = State(initialValue: HandDraft(tool, now: now))
    }

    var body: some View {
        let problem = draft.problem(at: now), ready = draft.tool(at: now) != nil
        ToolPageHeader(text: ToolPageText(tool, now: now)) {}
        HandField(label: "Left right now") {
            TextField("Left right now, percent", text: $draft.left, prompt: Text("Percent").foregroundStyle(Theme.muted))
                .textFieldStyle(.plain).focused($focused).onSubmit(submit).monospacedDigit()
                .modifier(HandBox(focused: focused))
                .onAppear { focused = true }
        }
        HandField(label: "Next reset") { HandDateField(date: $draft.reset, now: now).modifier(HandBox(inset: 0)) }
        Hairline()
        HandUsagePage(tool: tool)
        HandFooter(text: problem ?? "Until you save, \(tool.name) shows a dash instead of an old number", warns: problem != nil) {
            Button("Save", action: submit).buttonStyle(ShellButton(strong: true)).opacity(ready ? 1 : 0.4).disabled(!ready)
                .keyboardShortcut(.defaultAction).fixedSize()
        }
    }

    private func submit() { if let next = draft.tool(at: now) { save(next) } }
}

/// Draws nothing for a tool without a usage page.
private struct HandUsagePage: View {
    let tool: HandTool
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let link = ToolPageText.usagePage(tool) {
            HandLine(title: "Usage page", detail: HandDraft.short(link.absoluteString)) {
                Button { openURL(link) } label: {
                    HStack(spacing: 8) {
                        Text("Open")
                        Image(systemName: "arrow.up.right").font(Theme.metaMedium).foregroundStyle(Theme.secondary)
                    }
                }.accessibilityLabel("Open the usage page")
            }
            Hairline()
        }
    }
}

/// What a button does, and the button.
private struct HandLine<Control: View>: View {
    let title: String, detail: String
    @ViewBuilder var control: Control

    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.bodyMedium).foregroundStyle(Theme.primary)
                Text(detail).font(Theme.meta).foregroundStyle(Theme.secondary).help(detail)
            }.lineLimit(1).accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            control.buttonStyle(ShellButton()).fixedSize()
        }.padding(.horizontal, 24).frame(height: 56)
    }
}
