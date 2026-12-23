import Foundation

/// How much was used on each of the last 13 weeks' days, from the readings kept on this Mac.
struct Activity: Equatable {
    struct Use: Equatable {
        let id: String, name: String, service: Service
        /// Share of the week's limit. Nil when only a shorter or longer limit was measured.
        var share: Double?
        /// Compares days and tools with different limits
        var weight: Double
    }
    struct Day: Equatable {
        let date: Date
        /// Something was read that day, used or not
        var read = false
        var uses: [Use] = []
        var weight: Double { uses.reduce(0) { $0 + $1.weight } }
        var used: Bool { weight >= Activity.least }
    }
    struct Track {
        let row: ToolRow, window: String, samples: [Sample]
    }

    static let weeks = 13
    /// Less than half a percent of a week is noise.
    static let least = 0.005

    /// From the first Monday until today
    private(set) var days: [Day]
    private let top: Double

    init(days: [Day]) {
        self.days = days
        top = days.map(\.weight).max() ?? 0
    }

    init(_ tracks: [Track], now: Date, calendar: Calendar = .current) {
        var days = Self.dates(now, calendar).map { Day(date: $0) }
        for track in tracks {
            let period = Window.period(track.window), week = 7 * 86400.0
            var amounts = [Double](repeating: 0, count: days.count)
            var index = 0, last: Sample?
            for sample in track.samples where sample.at <= now {
                defer { last = sample }
                guard sample.at >= days[0].date else { continue }
                while index + 1 < days.count, days[index + 1].date <= sample.at { index += 1 }
                days[index].read = true
                // A rise is a reset, not use.
                if let last, last.share > sample.share { amounts[index] += last.share - sample.share }
            }
            for (index, amount) in amounts.enumerated() where amount > 0 {
                let weight = amount * (period.map { $0 / week } ?? 1)
                guard weight >= Self.least else { continue }
                days[index].uses.append(Use(id: track.row.id, name: track.row.name, service: track.row.service,
                                            share: period == week ? amount : nil, weight: weight))
            }
        }
        for index in days.indices { days[index].uses.sort { $0.weight > $1.weight } }
        self.init(days: days)
    }

    static func dates(_ now: Date, _ calendar: Calendar = .current) -> [Date] {
        let today = calendar.startOfDay(for: now), sinceMonday = (calendar.component(.weekday, from: today) + 5) % 7
        return (0..<(weeks - 1) * 7 + sinceMonday + 1).reversed().map {
            calendar.startOfDay(for: calendar.date(byAdding: .day, value: -$0, to: today)!)
        }
    }

    /// 0 is not used, 4 is close to the busiest day. Nil is no data.
    func level(_ day: Day) -> Int? {
        guard day.read else { return nil }
        guard day.used, top > 0 else { return 0 }
        return min(4, max(1, Int((day.weight / top * 4).rounded(.up))))
    }

    var readDays: Int { days.count(where: \.read) }
    /// Too early to say anything about habits
    var isNew: Bool { readDays < 7 }

    func sentence(tool: Bool = false, calendar: Calendar = .current) -> String {
        if isNew { return tool ? "Fills in as you use it" : "Fills in as you use your tools" }
        if readDays >= 21, days.count(where: \.used) >= 10, let weekday = busiest(calendar) {
            var names = calendar
            names.locale = Locale(identifier: "en_US")
            return "Busiest on \(names.weekdaySymbols[weekday - 1])s"
        }
        return "Used on \(days.count(where: \.used)) of \(readDays) days"
    }

    /// Only when one weekday clearly stands out
    private func busiest(_ calendar: Calendar) -> Int? {
        let groups = Dictionary(grouping: days.filter(\.read)) { calendar.component(.weekday, from: $0.date) }.filter { $0.value.count >= 3 }
        let averages = groups.map { (day: $0.key, weight: $0.value.reduce(0) { $0 + $1.weight } / Double($0.value.count)) }.sorted { $0.weight > $1.weight }
        guard averages.count > 1, averages[0].weight >= Self.least, averages[0].weight >= averages[1].weight * 1.15 else { return nil }
        return averages[0].day
    }

    /// By the number of days, because the tools' limits can't be compared with each other
    var mostUsed: [(use: Use, days: Int)] {
        guard !isNew else { return [] }
        let all = Dictionary(grouping: days.flatMap(\.uses), by: \.id).values.map { uses in
            (use: uses[0], days: uses.count, weight: uses.reduce(0) { $0 + $1.weight })
        }
        guard all.count > 1 else { return [] }
        return all.sorted { ($1.days, $1.weight, $0.use.name) < ($0.days, $0.weight, $1.use.name) }.prefix(4).map { ($0.use, $0.days) }
    }

    func only(_ id: String) -> Activity {
        Activity(days: days.map { day in
            var day = day
            day.uses.removeAll { $0.id != id }
            return day
        })
    }
}

@MainActor extension Dashboard {
    /// Nil when the app reads none of the tools itself. `id` limits it to one tool.
    func activity(_ id: String? = nil) -> Activity? {
        let rows = tools.filter { id == nil || $0.id == id }
        guard !rows.isEmpty else { return nil }
        if isDemo { return Self.demoActivity(rows, now: now) }
        return Activity(rows.compactMap { row in
            history.track(row.id).map { Activity.Track(row: row, window: $0.window, samples: $0.samples) }
        }, now: now)
    }

    /// Looks like the Figma screens and never changes.
    private static func demoActivity(_ rows: [ToolRow], now: Date) -> Activity {
        let calendar = Calendar.current
        let habits: [Service: Double] = [.claude: 1, .codex: 0.7, .gemini: 0.45, .grok: 0.3, .muse: 0.18, .duet: 0.12]
        let days = Activity.dates(now).enumerated().map { index, date in
            var day = Activity.Day(date: date, read: index >= 23)
            guard day.read else { return day }
            let weekday = calendar.component(.weekday, from: date)
            let mood = weekday == 3 ? 1 : weekday == 1 || weekday == 7 ? 0.2 : 0.55
            for row in rows {
                let habit = habits[row.service] ?? 0
                // Mixes the bits, so days next to each other look unrelated
                func random(_ salt: UInt64) -> Double {
                    var x = row.id.unicodeScalars.reduce(salt) { $0 &* 31 &+ UInt64($1.value) } &+ UInt64(index) &* 0x9e37_79b9_7f4a_7c15
                    x = (x ^ (x >> 30)) &* 0xbf58_476d_1ce4_e5b9
                    x = (x ^ (x >> 27)) &* 0x94d0_49bb_1331_11eb
                    return Double((x ^ (x >> 31)) % 1000) / 1000
                }
                let chance = random(1), much = random(2)
                guard chance < habit * (0.45 + mood * 0.55) else { continue }
                let share = (0.04 + 0.3 * habit * mood * (0.35 + 0.65 * much))
                day.uses.append(Activity.Use(id: row.id, name: row.name, service: row.service, share: share, weight: share))
            }
            day.uses.sort { $0.weight > $1.weight }
            return day
        }
        return Activity(days: days)
    }
}
