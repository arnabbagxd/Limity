import AppKit
import SwiftUI

/// Add a tool the app can't read, or change one. Two steps: its name, then its limit.
/// It saves by itself. `done` runs after saving or removing, `cancel` when the person backs out.
struct AddToolView: View {
    let dashboard: Dashboard
    /// Room for the window buttons. Use 24 where there are none.
    private let top: CGFloat
    /// Fills a page of the main window, with Back in the bar. Otherwise it is a 520 point sheet.
    private let page: Bool
    private let done: () -> Void, cancel: () -> Void

    @State private var search: String
    @State private var draft: HandDraft?
    @State private var removing = false
    @FocusState private var focus: Field?
    @Environment(\.openURL) private var openURL

    private enum Field { case name, left }

    init(dashboard: Dashboard, editing: HandTool? = nil, search: String = "", top: CGFloat = 52, page: Bool = false,
         done: @escaping () -> Void = {}, cancel: @escaping () -> Void = {}) {
        self.dashboard = dashboard; self.top = top; self.page = page; self.done = done; self.cancel = cancel
        _search = State(initialValue: search)
        _draft = State(initialValue: editing.map { HandDraft($0, now: dashboard.now) })
    }

    var body: some View {
        Group {
            if page {
                VStack(spacing: 0) {
                    PageBar(title: draft?.original?.name ?? "Add a tool", back: back)
                    ScrollView { form.padding(.bottom, 16) }
                }
            } else { form.frame(width: 520).fixedSize(horizontal: false, vertical: true) }
        }
        .background(Theme.window)
        .onExitCommand(perform: back)
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let draft { limit(draft) } else { name }
        }
    }

    private func heading(_ draft: HandDraft) -> String { (draft.original == nil ? "Track " : "Update ") + draft.name }

    private func title(_ text: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(text).font(Theme.title).foregroundStyle(Theme.primary).lineLimit(1).truncationMode(.tail)
                .frame(height: 32).accessibilityAddTraits(.isHeader)
            Text(detail).font(Theme.body).foregroundStyle(Theme.secondary)
        }.padding(EdgeInsets(top: page ? 8 : top, leading: 24, bottom: page ? 24 : 20, trailing: 24))
    }

    private func footer(_ text: String, warns: Bool = false, @ViewBuilder _ buttons: () -> some View) -> some View {
        HStack(spacing: 16) {
            HStack(spacing: 6) {
                if warns { WindowIcon(kind: .warning, size: 14).foregroundStyle(Theme.secondary) }
                Text(text).font(Theme.meta).foregroundStyle(warns ? Theme.primary : Theme.muted).lineLimit(2)
            }
            Spacer(minLength: 0)
            buttons()
        }.padding(.horizontal, 24).frame(height: 60)
    }

    private func plain(_ text: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(text).font(Theme.bodyMedium).foregroundStyle(Theme.primary).frame(height: 28).contentShape(Rectangle()) }
            .buttonStyle(.plain).fixedSize()
    }

    // MARK: Name

    private var typed: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    @ViewBuilder private var name: some View {
        let found = Library.search(typed, limit: 4)
        let own = !typed.isEmpty && !found.contains { Library.same($0.name, typed) }
        title("Add another tool", "Type the name of the tool you use")
        TextField("Tool name", text: $search, prompt: Text(page ? "Name of the tool" : "Perplexity, Suno, Replit").foregroundStyle(Theme.muted))
            .textFieldStyle(.plain).font(Theme.body).foregroundStyle(Theme.primary)
            .focused($focus, equals: .name)
            .onSubmit { if let first = found.first { pick(first) } else if own { pickOwn() } }
            .padding(.horizontal, 12).frame(height: 36)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(focus == .name ? Theme.primary : Theme.lineStrong) }
            .padding(.horizontal, 24).padding(.bottom, 20)
            .onAppear { focus = .name }
        ForEach(Array(found.enumerated()), id: \.element.id) { index, tool in
            let mine = existing(tool), readable = tool.service != nil
            row(LibraryMark(tool: tool, name: tool.name),
                mine == nil && !readable ? "Track \(tool.name) yourself" : tool.name,
                mine != nil ? "Already in your list"
                    : readable ? "\(appName) reads this one by itself, so there’s nothing to type"
                    : detail(tool, first: index == 0),
                mine != nil ? "Update" : readable ? "Connect" : "Continue", strong: index == 0) { pick(tool) }
        }
        if own {
            let mine = ownExisting != nil
            row(LibraryMark(tool: nil, name: typed), mine ? typed : found.isEmpty ? "Track \(typed) yourself" : "Use the name “\(typed)”",
                mine ? "Already in your list" : found.isEmpty ? "It’s not on our list, so it keeps your name and gets a letter"
                    : "We don’t have its logo, so it gets a letter",
                mine ? "Update" : "Continue", strong: found.isEmpty, action: pickOwn)
        }
        if page, typed.isEmpty { popular }
        Hairline()
        footer(footnote(found.first)) { if !page { plain("Back", back) } }
    }

    private func footnote(_ first: LibraryTool?) -> String {
        guard !typed.isEmpty else {
            return page ? "You enter what’s left for these, because \(appName) can’t read them by itself yet" : "Any AI tool works, even one we don’t know"
        }
        guard let first else { return "We can’t read this tool’s limit automatically yet" }
        return first.service == nil ? "We can’t read \(first.name)’s limit automatically yet" : "You sign in on each tool’s own page"
    }

    private static let popular = ["perplexity", "github-copilot", "microsoft-copilot", "deepseek", "midjourney", "elevenlabs",
                                  "suno", "runway", "replit", "lovable", "notion", "grammarly"].compactMap(Library.tool)

    @ViewBuilder private var popular: some View {
        Text("Popular tools").font(Theme.heading).foregroundStyle(Theme.primary).frame(height: 20)
            .padding(EdgeInsets(top: 12, leading: 24, bottom: 12, trailing: 24)).accessibilityAddTraits(.isHeader)
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 8)], spacing: 8) {
            ForEach(Self.popular) { tool in
                Button { pick(tool) } label: {
                    HStack(spacing: 12) {
                        LibraryMark(tool: tool, name: tool.name)
                        Text(tool.name).font(Theme.bodyMedium).foregroundStyle(Theme.primary).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 12).frame(height: 44)
                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.hairline) }
                    .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("Track \(tool.name) yourself")
            }
        }.padding(.horizontal, 24).padding(.bottom, 24)
    }

    private func row(_ mark: LibraryMark, _ title: String, _ detail: String, _ button: String, strong: Bool,
                     action: @escaping () -> Void) -> some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(spacing: 12) {
                HStack(spacing: 12) {
                    mark
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(Theme.bodyMedium).foregroundStyle(Theme.primary)
                        Text(detail).font(Theme.meta).foregroundStyle(Theme.secondary)
                    }.lineLimit(1)
                }.accessibilityElement(children: .combine)
                Spacer(minLength: 0)
                Button(button, action: action).buttonStyle(ShellButton(strong: strong)).fixedSize()
                    .accessibilityLabel("\(button), \(title)")
            }.padding(.horizontal, 24).frame(height: 64)
        }
    }

    /// Says why a tool with another name is listed, such as Grok Build for "cursor".
    private func detail(_ tool: LibraryTool, first: Bool) -> String {
        if let other = Library.otherName(typed, of: tool) { return "Matches " + other }
        if first { return "You enter what’s left, and update it when it changes" }
        return tool.category.rawValue.prefix(1).uppercased() + tool.category.rawValue.dropFirst()
    }

    private var ownExisting: HandTool? { dashboard.prefs.byHand.first { $0.library == nil && Library.same($0.name, typed) } }
    private func existing(_ tool: LibraryTool) -> HandTool? { dashboard.prefs.byHand.first { $0.library == tool.id } }

    private func pick(_ tool: LibraryTool) {
        if let mine = existing(tool) { draft = HandDraft(mine, now: dashboard.now) }
        // The list of tools to connect is where the person came from.
        else if tool.service != nil { cancel() }
        else { draft = HandDraft(name: tool.name, tool: tool, now: dashboard.now) }
    }

    private func pickOwn() {
        draft = ownExisting.map { HandDraft($0, now: dashboard.now) } ?? HandDraft(name: typed, tool: nil, now: dashboard.now)
    }

    // MARK: Limit

    @ViewBuilder private func limit(_ draft: HandDraft) -> some View {
        let problem = draft.problem(at: dashboard.now), ready = draft.tool(at: dashboard.now) != nil, link = HandDraft.url(draft.usagePage), editing = draft.original != nil
        let fields = Binding { self.draft ?? draft } set: { self.draft = $0 }
        title(heading(draft), "Copy these from its usage page")
        field("Limit resets every") { periods(fields) }
        field("Left right now") {
            box(focus == .left) {
                TextField("Left right now, percent", text: fields.left, prompt: Text("80%").foregroundStyle(Theme.muted))
                    .textFieldStyle(.plain).focused($focus, equals: .left).onSubmit(save).monospacedDigit()
            }.onAppear { focus = .left }
        }
        if draft.period != .never {
            field("Next reset") {
                box(false) { HandDateField(date: fields.reset).frame(maxWidth: .infinity, alignment: .leading) }
            }
        }
        field("Usage page, optional") {
            box(false) {
                HStack(spacing: 8) {
                    TextField("Usage page, optional", text: fields.usagePage, prompt: Text("Web address").foregroundStyle(Theme.muted))
                        .textFieldStyle(.plain).onSubmit(save)
                    if let link {
                        Button { openURL(link) } label: {
                            Image(systemName: "arrow.up.right").font(Theme.metaMedium).foregroundStyle(Theme.secondary)
                                .frame(width: 20, height: 24).contentShape(Rectangle())
                        }.buttonStyle(.plain).help("Open the usage page").accessibilityLabel("Open the usage page")
                    }
                }
            }
        }
        Hairline()
        footer(problem ?? (draft.period == nil ? "Choose how often the limit resets" : reassurance), warns: problem != nil) {
            if editing { plain("Remove") { removing = true } }
            if !page { plain(editing ? "Cancel" : "Back", back) }
            Button(editing ? "Save" : draft.name.count > 18 ? "Add tool" : "Add \(draft.name)", action: save)
                .buttonStyle(ShellButton(strong: true)).opacity(ready ? 1 : 0.4).disabled(!ready)
                .keyboardShortcut(.defaultAction).fixedSize()
        }
        .confirmationDialog("Remove \(draft.name)?", isPresented: $removing) {
            Button("Remove", role: .destructive) {
                if let tool = draft.original { dashboard.remove(tool) }
                done()
            }
        } message: { Text("The numbers you entered are deleted") }
    }

    private var reassurance: String {
        let text = "You can change this any time"
        guard page, dashboard.prefs.mode == .average, dashboard.share != nil else { return text }
        return text + ". It doesn’t count in your \(dashboard.menuText) average, because you type it in"
    }

    private func field(_ label: String, @ViewBuilder _ control: () -> some View) -> some View {
        VStack(spacing: 0) {
            Hairline()
            HStack(spacing: 16) {
                Text(label).font(Theme.body).foregroundStyle(Theme.primary).fixedSize().accessibilityHidden(true)
                Spacer(minLength: 0)
                control()
            }.padding(.horizontal, 24).frame(height: 52)
        }
    }

    private func box(_ focused: Bool, @ViewBuilder _ content: () -> some View) -> some View {
        content().font(Theme.body).foregroundStyle(Theme.primary)
            .padding(.horizontal, 12).frame(width: page ? 280 : 240, height: 32)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 8))
            .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(focused ? Theme.primary : Theme.lineStrong) }
    }

    /// "Never" is only offered where credits are a balance, or where it was chosen before.
    private func periods(_ draft: Binding<HandDraft>) -> some View {
        let value = draft.wrappedValue
        let balance = value.period == .never || value.original?.period == .never || value.library.flatMap(Library.tool)?.limit == .credits
        return HStack(spacing: 2) {
            ForEach(HandTool.Period.allCases.filter { $0 != .never || balance }, id: \.self) { item in
                let selected = value.period == item
                Button { draft.wrappedValue.period = item } label: {
                    Text(item.rawValue).font(Theme.bodyMedium).foregroundStyle(selected ? Theme.primary : Theme.secondary)
                        .padding(.horizontal, balance ? 12 : 14).frame(height: 24)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 6).fill(Theme.selected).shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2).background(Theme.control, in: RoundedRectangle(cornerRadius: 8)).fixedSize()
        .accessibilityElement(children: .contain).accessibilityLabel("Limit resets every")
    }

    // MARK: Actions

    private func save() {
        guard let tool = draft?.tool(at: dashboard.now) else { return }
        dashboard.save(tool)
        done()
    }

    private func back() {
        if let draft, draft.original == nil { self.draft = nil } else { cancel() }
    }
}

/// A date and time typed in place, without the system's own border. SwiftUI's picker can't leave it out.
struct HandDateField: NSViewRepresentable {
    @Binding var date: Date

    func makeNSView(context: Context) -> NSDatePicker {
        let picker = NSDatePicker()
        picker.datePickerStyle = .textField
        picker.datePickerElements = [.yearMonthDay, .hourMinute]
        picker.isBordered = false
        picker.isBezeled = false
        picker.drawsBackground = false
        picker.font = .systemFont(ofSize: 13)
        picker.target = context.coordinator
        picker.action = #selector(Coordinator.changed)
        picker.setAccessibilityLabel("Next reset")
        return picker
    }

    func updateNSView(_ picker: NSDatePicker, context: Context) {
        context.coordinator.date = $date
        if picker.dateValue != date { picker.dateValue = date }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSDatePicker, context: Context) -> CGSize? { nsView.fittingSize }

    func makeCoordinator() -> Coordinator { Coordinator(date: $date) }

    @MainActor final class Coordinator: NSObject {
        var date: Binding<Date>
        init(date: Binding<Date>) { self.date = date }
        @objc func changed(_ picker: NSDatePicker) { date.wrappedValue = picker.dateValue }
    }
}
