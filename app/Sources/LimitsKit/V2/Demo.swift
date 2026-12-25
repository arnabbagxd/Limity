import Foundation

/// Sample readings that match the Figma screens. Never mixed with real ones.
@MainActor extension Dashboard {
    /// Wednesday 23 December 2026, 10:40 AM, in the Mac's own time zone
    static let demoNow = Calendar(identifier: .gregorian).date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 10, minute: 40))!

    static func demo(prefs: Prefs? = nil) -> Dashboard {
        let now = demoNow, hour = 3600.0
        func w(_ name: String, _ share: Double, _ hours: Double?) -> Window {
            try! Window(name, .fraction(share), hours.map { now + $0 * hour })
        }
        func history(_ share: Double, _ hoursLeft: Double) -> [Sample] {
            let start = 168 - hoursLeft
            return stride(from: 0.0, through: start, by: 2).map { t in
                Sample(at: now - (start - t) * hour, share: 1 - (1 - share) * pow(t / max(start, 1), 0.9))
            }
        }
        func row(_ service: Service, _ short: Window?, _ long: Window, _ left: Double, _ outlook: Outlook, _ note: String? = nil) -> ToolRow {
            ToolRow(id: service.rawValue, service: service, name: service.short, note: note, short: short, long: long,
                    outlook: outlook, samples: history(long.remaining.share, left))
        }
        // Hours from 10:40 AM to a time on another day
        func at(_ day: Double, _ time: Double) -> Double { day * 24 + time - 10 - 40.0 / 60 }
        func span(_ from: Double, _ to: Double) -> ClosedRange<Date> { now + from * hour ... now + to * hour }
        let thursday = at(1, 13.5), friday = at(2, 18), saturday = at(3, 8), sunday = at(4, 22 + 50.0 / 60), monday = at(5, 9), tuesday = at(6, 8)
        var claude = row(.claude, w("5 hours", 0.62, at(0, 12.5)), w("Weekly", 0.14, thursday), thursday,
                         .runsOut(span(at(1, 5), at(1, 12)), reset: now + thursday * hour))
        claude.others = [w("Sonnet", 0.91, thursday)]
        claude.bank = Bank([Grant(count: 2, end: now + friday * hour)], now: now)
        let rows = [
            claude,
            row(.gemini, w("5 hours", 1, nil), w("Weekly", 0.53, friday), friday, .lasts(spare: 0.3)),
            row(.grok, nil, w("Weekly", 0.59, monday), monday, .runsOut(span(at(2, 18), at(3, 19)), reset: now + monday * hour)),
            row(.duet, w(Window.daily, 0.66, at(1, 0)), w("Weekly", 0.82, saturday), saturday, .lasts(spare: 0.7), "Extra credit"),
            row(.codex, w("5 hours", 0.88, 4.2), w("Weekly", 0.71, sunday), sunday, .lasts(spare: 0.2), "Codex limits"),
            row(.muse, nil, w("Weekly", 0.88, tuesday), tuesday, .lasts(spare: 0.25))
        ]
        let scratch = FileManager.default.temporaryDirectory.appending(path: "limits2-demo-" + UUID().uuidString)
        let store = Store(file: scratch.appending(path: "status.json"))
        store.now = now
        // Nothing is sent for sample data, so there is nothing to say about it
        let prefs = prefs ?? .scratch()
        prefs.toldAboutUsage = true
        return Dashboard(store: store, prefs: prefs, history: History(file: scratch.appending(path: "history.json")), demo: rows)
    }
}
