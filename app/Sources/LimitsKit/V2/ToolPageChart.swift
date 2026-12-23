import SwiftUI

/// The forecast at the page's full size. `WindowChart` works out every number, this only draws them larger, with a scale.
struct ToolPageChart: View {
    static let signedOut = "No estimate while signed out"
    static let tooEarly = "The estimate appears here once there is enough history"

    let chart: WindowChart
    let name: String
    /// When the last reading was, if the numbers are old
    let readAt: Date?
    let caption: String?

    /// Nil when too little was measured to draw anything honest.
    init?(_ row: ToolRow, text: ToolPageText, now: Date) {
        var row = row
        readAt = switch text.old { case .at(let date): date; default: nil }
        if let readAt {
            // Nothing is drawn after the last reading, whatever the reason it is old.
            row.state = .stale(.web, since: readAt)
            if case .usedUp = row.outlook {} else { row.outlook = .unknown(text.action == .signIn ? Self.signedOut : "Waiting for a fresh reading") }
        }
        guard let chart = WindowChart(row, now: now), let window = row.forecasted else { return nil }
        self.chart = chart
        name = WindowWords.limit(window)
        caption = switch row.outlook {
        case .lasts: nil // The line under the title says it
        case .usedUp: "Nothing left until it resets"
        case .unknown(ToolPageText.tooEarly): Self.tooEarly
        default: chart.caption
        }
    }

    private static let top: CGFloat = 8, base: CGFloat = 264, scale: CGFloat = 45
    private var tall: CGFloat { Self.base - Self.top }

    var body: some View {
        Canvas { context, size in draw(context, size) }
            .frame(height: 288)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(chart.summary(name)).accessibilityAddTraits(.isImage)
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let top = Self.top, base = Self.base, plot = size.width - Self.scale, end = plot - 1
        func x(_ date: Date) -> CGFloat { end * chart.position(date) }
        func fill(_ rect: CGRect, _ color: Color) { context.fill(Path(rect), with: .color(color)) }
        func text(_ string: String, _ color: Color) -> (GraphicsContext.ResolvedText, CGSize) {
            let resolved = context.resolve(Text(string).font(Theme.meta).foregroundStyle(color))
            return (resolved, resolved.measure(in: size))
        }

        for share in [0, 0.5, 1.0] {
            let y = base - tall * share
            fill(CGRect(x: 0, y: y, width: plot, height: 1), Theme.hairline)
            let (label, box) = text(WindowWords.percent(share), Theme.muted)
            context.draw(label, in: CGRect(origin: CGPoint(x: size.width - box.width, y: y - 8), size: box))
        }

        // Tops of the bars, so the caption can stay clear of them
        var bars: [(x: CGFloat, top: CGFloat)] = []
        for left in stride(from: 0, to: end - 3, by: 6) {
            let date = chart.start + chart.length * (left + 1.5) / end
            let measured = chart.measured(date)
            guard let share = measured ?? chart.estimate(date), share > 0 || (measured == nil && chart.share > 0) else { continue }
            let height = max(1, tall * share)
            let color = readAt != nil ? Theme.level.opacity(0.4) : (share <= 0.2 ? Theme.lowFill : Theme.level).opacity(measured == nil ? 0.45 : 1)
            fill(CGRect(x: left, y: base - height, width: 3, height: height), color)
            bars.append((left, base - height))
        }
        func clear(_ from: CGFloat, _ to: CGFloat) -> CGFloat { bars.filter { $0.x + 3 > from && $0.x < to }.map(\.top).min() ?? base }

        var resetLeft = plot
        if let reset = chart.reset {
            fill(CGRect(x: end, y: top, width: 1, height: tall), Theme.lineStrong)
            let clock = WallClock()
            // The limits above name the day. In a month it isn't clear without it.
            let (label, box) = text("Resets " + (chart.length > 8 * 86400 ? clock.moment(reset, now: chart.now) : clock.time(reset)), Theme.secondary)
            resetLeft = plot - box.width
            context.draw(label, in: CGRect(origin: CGPoint(x: resetLeft, y: 272), size: box))
        }

        let current = readAt ?? chart.now, line = min(x(current), end)
        var lineTop = max(top, clear(line - 6, line + 6) - 24)
        if case .runsOut(let range, _) = chart.outlook {
            let from = x(range.lowerBound)
            fill(CGRect(x: from, y: base + 3, width: max(3, x(range.upperBound) - from), height: 3), Theme.lowFill)
        }
        if let caption {
            let (label, box) = text(caption, chart.outlook.warns ? Theme.lowText : Theme.secondary)
            var middle = (line + end) / 2
            if case .runsOut(let range, _) = chart.outlook { middle = x(Words.middle(range)) }
            let left = max(0, min(middle - box.width / 2, end - 5 - box.width)), right = left + box.width
            // In the empty space after the line if it fits there, otherwise above the bars
            let free = left > line + 8 && clear(left, right) == base
            var y = free ? 188 : max(top + 4, min(clear(left - 4, right + 4), line > left ? lineTop + 24 : base) - 48)
            // Not across the 50% line
            let half = base - tall / 2
            if y < half + 2, y + box.height > half - 2 { y = half - box.height - 4 }
            context.draw(label, in: CGRect(origin: CGPoint(x: left, y: y), size: box))
            if line > left - 4, line < right + 4 { lineTop = max(lineTop, y + box.height + 8) }
        }
        fill(CGRect(x: line, y: lineTop, width: 1, height: base - lineTop), Theme.primary)

        let (label, box) = text(readAt.map { "Last read " + WallClock().moment($0, now: chart.now) } ?? "Now", Theme.primary)
        let now = CGRect(origin: CGPoint(x: max(0, min(line - box.width / 2, resetLeft - 8 - box.width)), y: 272), size: box)
        context.draw(label, in: now)

        var previous: CGFloat = -.infinity
        for tick in chart.ticks(spacing: chart.length * 56 / plot) {
            let (label, box) = text(tick.text, Theme.muted)
            let frame = CGRect(origin: CGPoint(x: x(tick.date), y: 272), size: box)
            guard frame.minX > previous + 8, frame.maxX < resetLeft - 8, !now.insetBy(dx: -8, dy: 0).intersects(frame) else { continue }
            context.draw(label, in: frame)
            previous = frame.maxX
        }
    }
}
