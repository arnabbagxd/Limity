import SwiftUI

/// What the forecast chart shows, worked out apart from the drawing.
struct WindowChart {
    let start: Date, end: Date, now: Date
    let reset: Date?
    let share: Double
    let outlook: Outlook
    let samples: [Sample]
    /// Nothing is known after this moment when the last checks failed
    let readUntil: Date

    /// Nil when too little was measured to draw anything honest.
    init?(_ row: ToolRow, now: Date) {
        guard let window = row.forecasted, !window.expired(now) else { return nil }
        let period = Window.period(window.name)
        let latest = window.resetsAt ?? now
        let known = period.map { latest - $0 }
        let inside = row.samples.filter { $0.at <= now && $0.at >= known ?? .distantPast }
        guard inside.count >= 3, let first = inside.first, let last = inside.last, last.at > first.at else { return nil }
        samples = inside
        start = window.resetsAt == nil ? first.at : known ?? first.at
        end = latest; reset = window.resetsAt; self.now = now
        share = window.remaining.share; outlook = row.outlook
        if case .stale(_, let since) = row.state { readUntil = min(since, now) } else { readUntil = now }
    }

    var length: TimeInterval { end.timeIntervalSince(start) }
    func position(_ date: Date) -> Double { min(1, max(0, date.timeIntervalSince(start) / length)) }

    /// The last reading at or before this moment. Nothing is drawn before the first one.
    func measured(_ date: Date) -> Double? {
        guard date <= readUntil else { return nil }
        return samples.last { $0.at <= date }?.share
    }

    func estimate(_ date: Date) -> Double? {
        guard date > now, let reset else { return nil }
        func fall(to share: Double, by when: Date) -> Double {
            let part = date.timeIntervalSince(now) / max(1, when.timeIntervalSince(now))
            return self.share + (share - self.share) * min(1, part)
        }
        switch outlook {
        case .unknown: return nil
        case .usedUp: return 0
        case .lasts(let spare): return fall(to: min(spare, share), by: reset)
        case .runsOut(let range, _):
            return fall(to: 0, by: Words.middle(range))
        }
    }

    /// Round times to label, at least `spacing` seconds apart.
    func ticks(spacing: TimeInterval) -> [(date: Date, text: String)] {
        let calendar = Calendar.current
        let hours = [1, 2, 3, 6, 12].first { Double($0) * 3600 >= spacing && length <= 2 * 86400 }
        let days = [1, 2, 7, 14, 28].first { Double($0) * 86400 >= spacing } ?? 90
        var result: [(Date, String)] = []
        var date = calendar.startOfDay(for: start)
        while date < end {
            if date > start {
                let text = hours != nil ? WallClock().time(date)
                    : length > 8 * 86400 ? date.formatted(.dateTime.day()) + " " + date.formatted(.dateTime.month(.abbreviated))
                    : WindowWords.weekday(date) + (result.isEmpty ? " " + date.formatted(.dateTime.day()) : "")
                result.append((date, text))
            }
            let next = hours.map { calendar.date(byAdding: .hour, value: $0, to: date) } ?? calendar.date(byAdding: .day, value: days, to: date)
            guard let next, next > date else { break }
            date = next
        }
        return result
    }

    var caption: String? {
        switch outlook {
        case .unknown(let why): why.isEmpty ? nil : why
        case .lasts: Words.outlook(outlook, now: now).1
        case .runsOut(let range, _): Words.likelyEmpty(range, now: now)
        case .usedUp: "Used up"
        }
    }

    /// "Your last 7 days"
    var basis: String? {
        switch outlook { case .lasts, .runsOut: break; default: return nil }
        guard let first = samples.first, let last = samples.last else { return nil }
        let hours = last.at.timeIntervalSince(first.at) / 3600
        if hours < 1.5 { return "Your last hour" }
        return hours < 36 ? "Your last \(Int(hours.rounded())) hours" : "Your last \(Int((hours / 24).rounded(.up))) days"
    }

    func summary(_ name: String) -> String {
        var parts = ["\(name) forecast", "\(WindowWords.percent(share)) left"]
        if let first = samples.first { parts.append("down from \(WindowWords.percent(first.share)) on \(WallClock().moment(first.at, now: now))") }
        if let caption { parts.append(caption) }
        if let reset { parts.append("resets \(WallClock().moment(reset, now: now))") }
        return parts.joined(separator: ", ")
    }
}

/// Opens under a row: the chart, then the other facts about the tool.
struct WindowForecast: View {
    let row: ToolRow
    let now: Date
    /// Names the limit when the list above is showing a different one
    let named: Bool

    var body: some View {
        let chart = WindowChart(row, now: now)
        VStack(alignment: .leading, spacing: 16) {
            if let chart {
                WindowChartView(chart: chart, title: named ? limitName : nil)
                    .frame(height: 108).padding(.trailing, 48)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(chart.summary(limitName)).accessibilityAddTraits(.isImage)
            } else {
                Text(sentence).font(Theme.body).foregroundStyle(Theme.secondary)
            }
            let facts = facts(chart)
            if !facts.isEmpty {
                WindowFlow(spacing: 32, line: 8) {
                    ForEach(facts, id: \.name) { fact in
                        HStack(spacing: 6) {
                            Text(fact.name).font(Theme.meta).foregroundStyle(Theme.secondary)
                            Text(fact.value).font(Theme.metaMedium).foregroundStyle(Theme.primary)
                        }.monospacedDigit().accessibilityElement(children: .combine)
                    }
                }
            }
        }
        .padding(EdgeInsets(top: 8, leading: 24, bottom: 21, trailing: 24))
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var limitName: String { row.forecasted.map(WindowWords.limit) ?? "Limit" }

    private var sentence: String {
        guard let window = row.forecasted else { return "No limit has been read yet" }
        if window.expired(now) { return "This limit has reset since the last check" }
        return "Not enough use measured yet to draw a forecast"
    }

    private func facts(_ chart: WindowChart?) -> [(name: String, value: String)] {
        var facts = row.others.filter { !$0.expired(now) }.map {
            (name: row.label(other: $0), value: WindowWords.percent($0.remaining.share) + " left")
        }
        if let bank = row.bank {
            // Bank only keeps its count inside the label, such as "2 banked resets".
            let count = String(bank.label.prefix { $0.isNumber })
            facts.append((count == "1" ? "Banked reset" : "Banked resets",
                          count + (bank.expiry.map { ", use by " + WindowWords.day($0) } ?? "")))
        }
        if let basis = chart?.basis { facts.append(("Estimate based on", basis)) }
        return facts
    }
}

private struct WindowChartView: View {
    let chart: WindowChart
    let title: String?
    private let base: CGFloat = 84, tall: CGFloat = 60

    var body: some View {
        Canvas { context, size in
            let end = size.width - 1
            func x(_ date: Date) -> CGFloat { end * chart.position(date) }
            func bar(_ x: CGFloat, _ share: Double, _ color: Color) {
                let height = max(2, tall * share)
                context.fill(Path(CGRect(x: x, y: base - height, width: 3, height: height)), with: .color(color))
            }
            for left in stride(from: 0, to: end - 3, by: 6) {
                let date = chart.start + chart.length * (left + 1.5) / end
                if let share = chart.measured(date) { bar(left, share, share <= 0.2 ? Theme.lowFill : Theme.level) }
                else if let share = chart.estimate(date) { bar(left, share, (share <= 0.2 ? Theme.lowFill : Theme.level).opacity(0.45)) }
            }

            var nowLabel: CGRect?, resetLeft = size.width
            func text(_ string: String, _ color: Color, _ font: Font = Theme.meta) -> (GraphicsContext.ResolvedText, CGSize) {
                let resolved = context.resolve(Text(string).font(font).foregroundStyle(color))
                return (resolved, resolved.measure(in: size))
            }
            if let reset = chart.reset {
                context.fill(Path(CGRect(x: end, y: 24, width: 1, height: 64)), with: .color(Theme.lineStrong))
                let clock = WallClock(), far = clock.distance(reset, from: chart.now) > 1
                let (label, box) = text("Resets " + (far ? clock.moment(reset, now: chart.now) : clock.time(reset)), Theme.secondary)
                resetLeft = size.width - box.width
                context.draw(label, in: CGRect(origin: CGPoint(x: resetLeft, y: 92), size: box))
            }
            do {
                let line = min(x(chart.now), end)
                context.fill(Path(CGRect(x: line, y: 44, width: 1, height: 44)), with: .color(Theme.primary))
                let (label, box) = text("Now", Theme.primary)
                let left = max(0, min(line - box.width / 2, resetLeft - 8 - box.width))
                let frame = CGRect(origin: CGPoint(x: left, y: 92), size: box)
                context.draw(label, in: frame)
                nowLabel = frame
            }
            var previous: CGFloat = -.infinity
            for tick in chart.ticks(spacing: chart.length * 56 / size.width) {
                let (label, box) = text(tick.text, Theme.muted)
                let frame = CGRect(origin: CGPoint(x: x(tick.date), y: 92), size: box)
                guard frame.minX > previous + 8, frame.maxX < resetLeft - 8,
                      nowLabel.map({ !$0.insetBy(dx: -12, dy: 0).intersects(frame) }) ?? true else { continue }
                context.draw(label, in: frame)
                previous = frame.maxX
            }

            var titleRight: CGFloat = 0
            if let title {
                let (label, box) = text(title, Theme.secondary, Theme.metaMedium)
                context.draw(label, in: CGRect(origin: CGPoint(x: 0, y: 4), size: box))
                titleRight = box.width + 16
            }
            var edge = size.width - 8
            if case .runsOut(let range, _) = chart.outlook {
                let from = x(range.lowerBound), to = max(from + 3, x(range.upperBound))
                context.fill(Path(CGRect(x: from, y: 86, width: to - from, height: 3)), with: .color(Theme.lowFill))
                edge = min(edge, to)
            }
            if let caption = chart.caption {
                let (label, box) = text(caption, chart.outlook.warns ? Theme.lowText : Theme.secondary)
                context.draw(label, in: CGRect(origin: CGPoint(x: max(titleRight, edge - box.width), y: 4), size: box))
            }
        }
    }
}

/// Left to right, wrapping to a new line when the window is narrow.
struct WindowFlow: Layout {
    let spacing: CGFloat, line: CGFloat

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], height: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, tall: CGFloat = 0, points: [CGPoint] = []
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width { x = 0; y += tall + line; tall = 0 }
            points.append(CGPoint(x: x, y: y))
            x += size.width + spacing; tall = max(tall, size.height)
        }
        return (points, y + tall)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        return CGSize(width: width.isFinite ? width : 600, height: arrange(width, subviews).height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, point) in zip(subviews, arrange(bounds.width, subviews).points) {
            view.place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y), proposal: .unspecified)
        }
    }
}
