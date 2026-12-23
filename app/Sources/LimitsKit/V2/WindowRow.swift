import SwiftUI

/// Column widths for a window size, taken from the Figma frames.
struct WindowColumns: Equatable {
    var tool: CGFloat, short: CGFloat, long: CGFloat, bar: CGFloat = 112
    /// The Outlook column's second line
    var detail: Bool
    let compact: Bool
    let filter: LimitFilter

    init(width: CGFloat, compact: Bool, filter: LimitFilter) {
        let narrow = width < 720
        self.compact = compact; self.filter = filter
        detail = !narrow && !compact
        switch (compact, narrow) {
        case (false, false): (tool, short, long) = filter == .all ? (176, 152, 160) : (176, 160, 160)
        case (false, true): (tool, short, long) = (144, 124, 132)
        case (true, false): (tool, short, long) = (216, filter == .all ? 112 : 184, 184)
        case (true, true): (tool, short, long, bar) = (164, filter == .all ? 96 : 132, 132, 64)
        }
        // A wide window shares its extra room between the first and the last column.
        tool += min(120, max(0, width - 800) * 0.4)
    }

    var showsShort: Bool { filter != .weekly }
    var showsLong: Bool { filter == .all || filter == .weekly }
    var height: CGFloat { compact ? 40 : 72 }
}

/// What the Outlook column says for a row.
struct WindowNote: Equatable {
    enum Action: String { case signIn = "Sign in", retry = "Retry" }
    var title = ""
    var detail: String?
    var warns = false
    var quiet = false
    var action: Action?

    @MainActor init(_ row: ToolRow, filter: LimitFilter, now: Date) {
        switch row.state {
        case .ok: describe(row, filter, now)
        case .checking: title = "Checking"; quiet = true
        case .offline: title = "You’re offline"; detail = "Checks again when you’re back"; quiet = true
        case .stale(let issue, let since):
            title = "Last read " + WallClock().moment(since, now: now); detail = WindowWords.short(issue); quiet = true
        case .needsSignIn: title = "Signed out"; action = .signIn
        case .notInstalled: title = "Not installed"; detail = "We couldn’t find its command"; quiet = true
        case .unavailable(let why): title = why; quiet = true
        case .failed(.login): title = "Signed out"; action = .signIn
        // Only a web page can ask for browser verification.
        case .failed(.challenge) where row.service.page != nil: title = "Site needs verification"; action = .signIn
        case .failed(let issue): title = WindowWords.short(issue); action = .retry
        }
    }

    private mutating func describe(_ row: ToolRow, _ filter: LimitFilter, _ now: Date) {
        let outlook = row.outlook(filter, now)
        (title, detail) = Words.outlook(row, filter: filter, now: now)
        warns = outlook.warns || !row.empty(filter, now).isEmpty
        if !warns, title != "Ready to start", case .unknown = outlook { quiet = true }
    }
}

struct WindowRow: View {
    let row: ToolRow
    let columns: WindowColumns
    let now: Date
    let open: Bool
    let hovering: Bool
    /// A check of this tool is running
    let busy: Bool
    let act: (WindowNote.Action) -> Void

    private var dimmed: Bool { row.state != .ok }

    var body: some View {
        let note = WindowNote(row, filter: columns.filter, now: now)
        HStack(spacing: 0) {
            tool.frame(width: columns.tool, alignment: .leading)
            if columns.showsShort { limit(row.short, tag: columns.filter == .all, column: columns.short) }
            if columns.showsLong { limit(row.long, tag: false, column: columns.long) }
            outlook(note)
            Spacer(minLength: 0)
            if open || hovering, row.forecasted != nil {
                WindowIcon(kind: .chevron).foregroundStyle(Theme.secondary)
                    .rotationEffect(.degrees(open ? 0 : -90)).padding(.trailing, 8)
            }
        }
        .monospacedDigit()
        .padding(.horizontal, 24)
        .frame(height: columns.height)
        .overlay(alignment: .leading) { WindowGrip().padding(.leading, 9).opacity(hovering ? 1 : 0) }
        .contentShape(Rectangle())
    }

    private var tool: some View {
        HStack(spacing: 10) {
            ToolMark(service: row.service, size: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(row.name).font(Theme.bodyMedium).foregroundStyle(Theme.primary).lineLimit(1).truncationMode(.tail)
                if let note = row.note, !columns.compact {
                    Text(note).font(Theme.meta).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
        }
        .padding(.trailing, 12).help(row.name)
    }

    private func limit(_ window: Window?, tag: Bool, column: CGFloat) -> some View {
        WindowLimit(window: window, tag: tag, column: column, columns: columns, now: now, dimmed: dimmed)
    }

    private func outlook(_ note: WindowNote) -> some View {
        HStack(alignment: note.action == nil ? .top : .center, spacing: 8) {
            if note.warns { WindowIcon(kind: .warning).foregroundStyle(Theme.lowText).padding(.top, 1) }
            VStack(alignment: .leading, spacing: 2) {
                Text(note.title).font(note.quiet ? Theme.body : Theme.bodyMedium)
                    .foregroundStyle(note.warns ? Theme.lowText : note.quiet ? Theme.secondary : Theme.primary)
                    .lineLimit(columns.compact ? 1 : 2)
                if columns.detail, let detail = note.detail {
                    Text(detail).font(Theme.meta).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }.help([note.title, note.detail].compactMap { $0 }.joined(separator: ", "))
            if let action = note.action {
                Button { act(action) } label: {
                    Text(busy ? "Checking" : action.rawValue).font(Theme.metaMedium).foregroundStyle(Theme.primary)
                        .padding(.horizontal, 10).frame(height: 24)
                        .background(Theme.control, in: RoundedRectangle(cornerRadius: 6)).fixedSize()
                }
                .buttonStyle(.plain).disabled(busy)
                .help(action == .signIn ? row.service.loginMessage ?? "Sign in to \(row.name)" : "Check \(row.name) again")
                .padding(.leading, 4)
            }
        }
    }

    /// The whole row as one sentence.
    @MainActor static func sentence(_ row: ToolRow, columns: WindowColumns, now: Date) -> String {
        let note = WindowNote(row, filter: columns.filter, now: now)
        var parts = [row.name] + [row.note].compactMap { $0 }
        for window in [columns.showsShort ? row.short : nil, columns.showsLong ? row.long : nil].compactMap({ $0 }) {
            let name = WindowWords.limit(window)
            parts.append(window.expired(now) ? "\(name) has reset"
                : "\(name) \(WindowWords.percent(window.remaining.share)) left, \(Words.reset(window, now: now).lowercased())")
        }
        return (parts + [note.title] + [note.detail].compactMap { $0 }).joined(separator: ", ")
    }
}

/// One limit in its column: the number, the bar and when it resets.
struct WindowLimit: View {
    let window: Window?
    let tag: Bool
    let column: CGFloat
    let columns: WindowColumns
    let now: Date
    let dimmed: Bool
    /// Said instead of the reset time
    var note: String?

    var body: some View {
        Group {
            if let window, !window.expired(now) {
                let share = window.remaining.share, name = window.name
                // A credit isn't weekly, so it says what it is.
                let label = tag || Window.period(name) == nil ? name : nil
                let number = Text(WindowWords.percent(share))
                    .foregroundStyle(dimmed ? Theme.muted : window.low ? Theme.lowText : Theme.primary)
                let meter = LevelBar(share: share, dimmed: dimmed).frame(width: columns.bar)
                if columns.compact {
                    HStack(spacing: 0) {
                        if tag {
                            number.font(Theme.bodyMedium)
                            Text(name).font(Theme.meta).foregroundStyle(Theme.muted).padding(.leading, 6)
                        } else {
                            number.font(Theme.bodyMedium).frame(width: 36, alignment: .leading)
                            meter.padding(.leading, 10)
                        }
                    }.lineLimit(1)
                } else {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            number.font(Theme.figure)
                            Spacer(minLength: 0)
                            if let label { Text(label).font(Theme.meta).foregroundStyle(Theme.muted) }
                        }.frame(width: 112, height: 24)
                        meter.padding(.top, 5).padding(.bottom, 5)
                        Text(note ?? Words.reset(window, now: now)).font(Theme.meta).foregroundStyle(dimmed ? Theme.muted : Theme.secondary)
                            .frame(height: 16)
                    }.lineLimit(1)
                }
            } else if window != nil {
                Text(columns.compact ? "–" : "Has reset").font(Theme.body).foregroundStyle(Theme.muted)
            } else {
                Text("–").font(Theme.body).foregroundStyle(Theme.muted)
            }
        }.frame(width: column, alignment: .leading)
    }
}

/// Six dots that show a row can be dragged
private struct WindowGrip: View {
    var body: some View {
        VStack(spacing: 3) {
            ForEach(0..<3, id: \.self) { _ in
                HStack(spacing: 3) { Circle().frame(width: 2.5); Circle().frame(width: 2.5) }.frame(height: 2.5)
            }
        }.foregroundStyle(Theme.muted).accessibilityHidden(true)
    }
}
