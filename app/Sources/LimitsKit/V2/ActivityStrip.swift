import SwiftUI

/// The strip above the limits: what was used on each day, and beside it the tools or models used most.
struct ActivityStrip: View {
    enum Side: Equatable {
        case tools
        /// Nil when the tool doesn't say which model was used
        case models([ModelShare]?)
    }

    static let height: CGFloat = 164
    let activity: Activity
    let side: Side
    /// The page's width
    let width: CGFloat
    @State private var pointed: Int?

    /// Room for the third column. Without it the models become one line under the title.
    private var wide: Bool { width >= 776 }
    /// The Overview's own columns, so everything lines up with the list below
    private var first: CGFloat { max(176, WindowColumns(width: width, compact: false, filter: .all).tool) }

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            summary.frame(width: first, height: 132, alignment: .topLeading)
            grid.frame(width: 312, height: 132, alignment: .topLeading)
            if wide {
                switch side {
                case .tools: tools
                case .models(let models?) where !models.isEmpty: ModelList(models: models)
                case .models: EmptyView()
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 24).padding(.vertical, 16).frame(height: Self.height)
        .overlay(alignment: .top) { Hairline() }
    }

    // MARK: Left

    private var summary: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Activity").font(Theme.heading).foregroundStyle(Theme.primary).accessibilityAddTraits(.isHeader)
            Text(activity.sentence(tool: side != .tools)).padding(.top, 4)
            if !wide, case .models(let models?) = side, let line = ModelList.sentence(models) { Text(line) }
            Spacer(minLength: 0)
            HStack(spacing: 4) {
                Text("Less").padding(.trailing, 4)
                ForEach(0..<5) { ActivityGrid.square($0) }
                Text("More").padding(.leading, 4)
            }.font(Theme.meta).foregroundStyle(Theme.muted).accessibilityHidden(true)
            HStack(spacing: 8) {
                Circle().fill(Theme.primary.opacity(0.25)).frame(width: 4, height: 4).frame(width: 12)
                Text("No data")
            }.font(Theme.meta).foregroundStyle(Theme.muted).padding(.top, 4).accessibilityHidden(true)
        }
        .font(Theme.body).foregroundStyle(Theme.secondary).padding(.trailing, 16)
    }

    // MARK: Days

    private var grid: some View {
        ActivityGrid(activity: activity, pointed: pointed)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active(let point) = phase { pointed = ActivityGrid.index(point, activity.days.count) } else { pointed = nil }
            }
            .overlay(alignment: .topLeading) {
                if let pointed, activity.days.indices.contains(pointed) {
                    let spot = ActivityGrid.spot(pointed)
                    ActivityTip(day: activity.days[pointed], named: side == .tools)
                        .fixedSize()
                        // Centered on the day, but clear of the column beside it
                        .alignmentGuide(.leading) { -min(spot.x + 6 - $0.width / 2, 304 - $0.width) }
                        .alignmentGuide(.top) { $0.height + 8 - spot.y }
                        .allowsHitTesting(false)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spoken).accessibilityAddTraits(.isImage)
    }

    private var spoken: String {
        guard let today = activity.days.last else { return "" }
        return "The last 3 months. " + activity.sentence(tool: side != .tools) + ". Today: " + ActivityTip.words(today, named: side == .tools)
    }

    // MARK: Right

    @ViewBuilder private var tools: some View {
        let list = activity.mostUsed
        if let most = list.first?.days {
            VStack(alignment: .leading, spacing: 8) {
                Text("Most used").font(Theme.meta).foregroundStyle(Theme.muted)
                VStack(spacing: 4) {
                    ForEach(list, id: \.use.id) { item in
                        HStack(spacing: 8) {
                            ToolMark(service: item.use.service, size: 16)
                            Text(item.use.name).font(Theme.body).foregroundStyle(Theme.primary).lineLimit(1).frame(width: 88, alignment: .leading)
                            Capsule().fill(Theme.muted).frame(width: max(4, 112 * Double(item.days) / Double(most)), height: 4)
                            Spacer(minLength: 0)
                        }
                        .frame(height: 24)
                        .accessibilityElement(children: .ignore).accessibilityLabel("\(item.use.name), used on \(item.days) days")
                    }
                }
            }.frame(width: 240, alignment: .leading)
        }
    }
}

/// The squares, one column for each week, with today last.
struct ActivityGrid: View {
    let activity: Activity
    let pointed: Int?

    private static let left: CGFloat = 36, top: CGFloat = 24, pitch: CGFloat = 16, size: CGFloat = 12
    private static let shades = [0.1, 0.25, 0.45, 0.7, 1]

    static func square(_ level: Int) -> some View {
        RoundedRectangle(cornerRadius: 3).fill(Theme.primary.opacity(shades[level])).frame(width: size, height: size)
    }

    static func spot(_ index: Int) -> CGPoint {
        CGPoint(x: left + CGFloat(index / 7) * pitch, y: top + CGFloat(index % 7) * pitch)
    }

    /// The day under a point. The gaps belong to the squares beside them.
    static func index(_ point: CGPoint, _ count: Int) -> Int? {
        let x = (point.x - left + 2) / pitch, y = (point.y - top + 2) / pitch
        guard x >= 0, y >= 0, y < 7 else { return nil }
        let index = Int(x) * 7 + Int(y)
        return index < count ? index : nil
    }

    var body: some View {
        Canvas { context, _ in
            func label(_ text: String, _ x: CGFloat, _ y: CGFloat) {
                context.draw(Text(text).font(Theme.meta).foregroundStyle(Theme.muted), at: CGPoint(x: x, y: y), anchor: .topLeading)
            }
            for (row, name) in [(0, "Mon"), (2, "Wed"), (4, "Fri")] { label(name, 0, Self.top + CGFloat(row) * Self.pitch - 2) }
            for (column, name) in months { label(name, Self.left + CGFloat(column) * Self.pitch, 0) }
            for (index, day) in activity.days.enumerated() {
                let spot = Self.spot(index)
                if let level = activity.level(day) {
                    context.fill(Path(roundedRect: CGRect(x: spot.x, y: spot.y, width: Self.size, height: Self.size), cornerRadius: 3),
                                 with: .color(Theme.primary.opacity(Self.shades[level])))
                } else {
                    context.fill(Path(ellipseIn: CGRect(x: spot.x + 4, y: spot.y + 4, width: 4, height: 4)), with: .color(Theme.primary.opacity(0.25)))
                }
                if index == pointed {
                    context.stroke(Path(roundedRect: CGRect(x: spot.x - 1.5, y: spot.y - 1.5, width: 15, height: 15), cornerRadius: 4.5),
                                   with: .color(Theme.primary), lineWidth: 1)
                }
            }
        }
    }

    /// Each month's name above the first week that has most of its days in it
    private var months: [(Int, String)] {
        let calendar = Calendar.current
        var list: [(Int, String)] = [], last = 0
        for column in 0..<Activity.weeks {
            guard let monday = activity.days.indices.contains(column * 7) ? activity.days[column * 7].date : nil,
                  let thursday = calendar.date(byAdding: .day, value: 3, to: monday) else { continue }
            let month = calendar.component(.month, from: thursday)
            // The last column has no room for a name.
            if month != last, column < Activity.weeks - 1 { list.append((column, thursday.formatted(.dateTime.month(.abbreviated).locale(Locale(identifier: "en_US"))))) }
            last = month
        }
        // Two names need two columns between them.
        return list.enumerated().filter { $0.offset + 1 >= list.count || list[$0.offset + 1].0 - $0.element.0 >= 2 }.map(\.element)
    }
}

/// What was used on the day under the pointer.
struct ActivityTip: View {
    let day: Activity.Day
    let named: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 16) {
                Text(Self.date(day.date)).font(Theme.metaMedium).foregroundStyle(Theme.primary)
                Spacer(minLength: 0)
                // Everywhere else a percentage is what's left.
                if day.used { Text("Used").foregroundStyle(Theme.muted) }
            }
            if !day.read { Text("No data").foregroundStyle(Theme.secondary) }
            else if !day.used { Text("Not used").foregroundStyle(Theme.secondary) }
            else {
                ForEach(Array(day.uses.prefix(4).enumerated()), id: \.element.id) { index, use in
                    HStack(spacing: 8) {
                        if named { Text(use.name).foregroundStyle(Theme.secondary).frame(minWidth: 64, alignment: .leading) }
                        Text(Self.amount(use, full: index == 0)).foregroundStyle(Theme.primary)
                    }
                }
                if day.uses.count > 4 { Text("\(day.uses.count - 4) more").foregroundStyle(Theme.muted) }
            }
        }
        .font(Theme.meta).monospacedDigit().lineLimit(1)
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(Theme.raised, in: RoundedRectangle(cornerRadius: 10))
        .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Theme.lineStrong) }
        .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
    }

    static func amount(_ use: Activity.Use, full: Bool) -> String {
        guard let share = use.share else { return "Used" }
        return "\(max(1, Int((share * 100).rounded())))%" + (full ? " of the week’s limit" : "")
    }

    static func date(_ date: Date) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US"); format.dateFormat = "EEE d MMM"
        return format.string(from: date)
    }

    static func words(_ day: Activity.Day, named: Bool) -> String {
        guard day.read else { return "no data" }
        guard day.used else { return "not used" }
        return day.uses.prefix(4).map { (named ? $0.name + " " : "") + amount($0, full: true) }.joined(separator: ", ")
    }
}

/// The models that wrote the most in the last 7 days.
struct ModelList: View {
    let models: [ModelShare]

    /// At most four lines, so the rest shares the last one.
    static func lines(_ models: [ModelShare]) -> [ModelShare] {
        guard models.count > 4 else { return models }
        return models.prefix(3) + [ModelShare(name: ModelUse.other, share: models.dropFirst(3).reduce(0) { $0 + $1.share })]
    }

    static func sentence(_ models: [ModelShare]) -> String? {
        guard let first = models.first, first.name != ModelUse.other else { return nil }
        return first.share >= 0.5 ? "Mostly \(first.name)" : "\(first.name) the most"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Most used models").font(Theme.meta).foregroundStyle(Theme.muted)
            VStack(spacing: 0) {
                ForEach(Self.lines(models), id: \.name) { model in
                    HStack(spacing: 12) {
                        Text(model.name).font(Theme.body).foregroundStyle(Theme.primary).lineLimit(1).frame(width: 100, alignment: .leading)
                        Capsule().fill(Theme.muted).frame(width: max(4, 88 * model.share), height: 4).frame(width: 88, alignment: .leading)
                        Text(model.share < 0.01 ? "<1%" : "\(Int((model.share * 100).rounded()))%").font(Theme.meta).monospacedDigit()
                            .foregroundStyle(Theme.secondary).frame(width: 28, alignment: .trailing)
                    }
                    .frame(height: 20).accessibilityElement(children: .combine)
                }
            }
            Text("Last 7 days, on this Mac").font(Theme.meta).foregroundStyle(Theme.muted)
        }.frame(width: 240, alignment: .leading)
    }
}

/// A tool page's strip. Reads the models when the page opens and every 10 minutes after that.
struct ToolPageActivity: View {
    let dashboard: Dashboard
    let row: ToolRow
    let width: CGFloat
    @State private var models: [ModelShare]?
    private static let use = ModelUse()

    var body: some View {
        if let activity = dashboard.activity(row.id) {
            ActivityStrip(activity: activity, side: .models(dashboard.isDemo ? Self.sample(row.service) : models), width: width)
                .task(id: row.service) {
                    models = nil
                    guard !dashboard.isDemo, row.service == .claude || row.service == .codex else { return }
                    let service = row.service
                    while !Task.isCancelled {
                        let work = Task(priority: .utility) { try await Self.use.shares(service) }
                        let found = try? await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
                        guard !Task.isCancelled else { return }
                        models = found ?? nil
                        try? await Task.sleep(for: .seconds(600))
                    }
                }
        }
    }

    static func sample(_ service: Service) -> [ModelShare]? {
        func list(_ all: KeyValuePairs<String, Double>) -> [ModelShare] { all.map { ModelShare(name: $0.key, share: $0.value) } }
        return switch service {
        case .claude: list(["Opus 5.6": 0.64, "Sonnet 5.6": 0.24, "Opus 5.5": 0.09, "Haiku 5.5": 0.03])
        case .codex: list(["GPT-6.2 Sol": 0.58, "GPT-6.1 Terra": 0.22, "GPT-6 Luna": 0.11, "GPT-6.2 Astra": 0.06, ModelUse.other: 0.03])
        default: nil
        }
    }
}

/// A line under the page's bar once something has scrolled beneath it.
struct ScrollEdge: ViewModifier {
    @Binding var scrolled: Bool
    func body(content: Content) -> some View {
        content.coordinateSpace(.named("page")).overlay(alignment: .top) { if scrolled { Hairline() } }
    }
}
extension View {
    func scrollMark(_ scrolled: Binding<Bool>) -> some View {
        onGeometryChange(for: Bool.self) { $0.frame(in: .named("page")).minY < -1 } action: { scrolled.wrappedValue = $0 }
    }
}
