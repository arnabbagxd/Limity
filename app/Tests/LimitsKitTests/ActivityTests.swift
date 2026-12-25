import AppKit
import Foundation
import SwiftUI
import Testing
@testable import LimitsKit

private let calendar = Calendar.current
/// Wednesday 23 December 2026, 10:40 AM
@MainActor private let now = Dashboard.demoNow
@MainActor private func at(_ daysAgo: Int, _ hour: Int = 9) -> Date {
    calendar.date(bySettingHour: hour, minute: 0, second: 0, of: calendar.date(byAdding: .day, value: -daysAgo, to: now)!)!
}
private func row(_ service: Service) -> ToolRow { ToolRow(id: service.rawValue, service: service, name: service.short) }
private func track(_ service: Service, _ samples: [(Date, Double)], _ window: String = "Weekly") -> Activity.Track {
    Activity.Track(row: row(service), window: window, samples: samples.map { Sample(at: $0.0, share: $0.1) })
}

@Suite @MainActor struct ActivityTests {
    @Test func startsOnMondayAndEndsToday() {
        let dates = Activity.dates(now)
        #expect(dates.count == 87)
        #expect(calendar.component(.weekday, from: dates[0]) == 2)
        #expect(calendar.isDate(dates.last!, inSameDayAs: now))
        #expect(Set(dates.map { calendar.startOfDay(for: $0) }).count == 87)
    }

    @Test func addsUpEachDaysUseAndSkipsResets() throws {
        let activity = Activity([track(.claude, [
            (at(3), 0.9), (at(3, 12), 0.7), (at(3, 15), 0.6), // 30%
            (at(2), 1), (at(2, 12), 0.95),                     // reset, then 5%
            (at(1), 0.95)                                      // read, not used
        ])], now: now)
        let days = Array(activity.days.suffix(4))
        #expect(abs(days[0].uses[0].share! - 0.3) < 1e-9 && abs(days[1].uses[0].share! - 0.05) < 1e-9)
        #expect(days[2].read && !days[2].used && !days[3].read)
        #expect(days.map(activity.level) == [4, 1, 0, nil])
        #expect(activity.days.dropLast(4).allSatisfy { !$0.read })
    }

    @Test func shortLimitsCountLessAndHaveNoPercentage() {
        let activity = Activity([track(.claude, [(at(1), 1), (at(1, 12), 0.5)]), track(.gemini, [(at(1), 1), (at(1, 12), 0)], "5 hours")], now: now)
        let uses = activity.days[85].uses
        #expect(uses.map(\.id) == ["Claude", "Gemini"] && uses[0].share == 0.5 && uses[1].share == nil)
        #expect(abs(uses[1].weight - 5.0 / 168) < 1e-9)
        #expect(ActivityTip.words(activity.days[85], named: true) == "Claude 50% of the week’s limit, Gemini Used")
    }

    @Test func saysOnlyWhatIsKnown() {
        func habit(_ days: Int, _ use: (Date) -> Double) -> Activity {
            var share = 1.0, samples: [(Date, Double)] = []
            for day in (1...days).reversed() {
                share = 1
                samples.append((at(day, 8), 1)); share -= use(at(day)); samples.append((at(day, 18), share))
            }
            return Activity([track(.claude, samples)], now: now)
        }
        let tuesday: (Date) -> Double = { calendar.component(.weekday, from: $0) == 3 ? 0.4 : 0.1 }
        #expect(habit(6, tuesday).sentence() == "Fills in as you use your tools")
        #expect(habit(6, tuesday).sentence(tool: true) == "Fills in as you use it")
        #expect(habit(14, tuesday).sentence() == "Used on 14 of 14 days")
        #expect(habit(30, tuesday).sentence() == "Busiest on Tuesdays")
        // No weekday stands out
        #expect(habit(30) { _ in 0.1 }.sentence() == "Used on 30 of 30 days")
        #expect(habit(30) { _ in 0 }.sentence() == "Used on 0 of 30 days")
    }

    @Test func mostUsedGoesByDays() {
        func daily(_ service: Service, _ days: Int, _ amount: Double) -> Activity.Track {
            track(service, (1...days).reversed().flatMap { [(at($0, 8), 1.0), (at($0, 18), 1 - amount)] })
        }
        let activity = Activity([daily(.claude, 5, 0.9), daily(.gemini, 12, 0.02), daily(.muse, 1, 0.5)], now: now)
        #expect(activity.mostUsed.map(\.use.id) == ["Gemini", "Claude", "Muse"] && activity.mostUsed.map(\.days) == [12, 5, 1])
        #expect(Activity([daily(.claude, 12, 0.1)], now: now).mostUsed.isEmpty) // Nothing to compare with
        // From the first day. With the same number of days, the one that used more of its limit is first.
        let first = Activity([daily(.gemini, 1, 0.1), daily(.claude, 1, 0.3), daily(.muse, 1, 0)], now: now)
        #expect(first.isNew && first.mostUsed.map(\.use.id) == ["Claude", "Gemini"] && first.mostUsed.map(\.days) == [1, 1])
    }

    @Test func pointsAtTheRightDay() {
        for index in [0, 6, 7, 50, 86] {
            let spot = ActivityGrid.spot(index)
            #expect(ActivityGrid.index(CGPoint(x: spot.x + 6, y: spot.y + 6), 87) == index)
        }
        let last = ActivityGrid.spot(86)
        #expect(ActivityGrid.index(CGPoint(x: last.x + 6, y: last.y + 22), 87) == nil) // Tomorrow
        #expect(ActivityGrid.index(CGPoint(x: 5, y: 60), 87) == nil && ActivityGrid.index(CGPoint(x: 100, y: 5), 87) == nil)
    }

    @Test func modelsFitFourLines() {
        let five = ToolPageActivity.sample(.codex)!
        #expect(ModelList.lines(five).map(\.name) == ["GPT-6.2 Sol", "GPT-6.1 Terra", "GPT-6 Luna", "Other models"])
        #expect(abs(ModelList.lines(five).reduce(0) { $0 + $1.share } - 1) < 1e-9)
        #expect(ModelList.sentence(five) == "Mostly GPT-6.2 Sol")
        #expect(ModelList.sentence([ModelShare(name: "Opus 5.6", share: 0.4), ModelShare(name: "Opus 5.5", share: 0.35)]) == "Opus 5.6 the most")
        #expect(ToolPageActivity.sample(.muse) == nil)
    }

    @Test func readsTheSavedHistoryQuickly() {
        let samples = (0..<8000).map { (step: Int) -> (Date, Double) in
            let ago = Double(8000 - step) * 900, used = Double(step % 600) / 600
            return (now - ago, 1 - used)
        }
        let rows = (0..<8).map { _ in track(.claude, samples) }
        let start = ContinuousClock.now
        _ = Activity(rows, now: now)
        #expect(ContinuousClock.now - start < .seconds(1))
    }

    /// Set ACTIVITY_SHOTS to a folder to save pictures.
    @Test func looks() throws {
        guard let folder = ProcessInfo.processInfo.environment["ACTIVITY_SHOTS"] else { return }
        let demo = Dashboard.demo()
        demo.prefs.introduced = true; demo.prefs.toldAboutUsage = true
        func save(_ name: String, _ view: some View, _ width: CGFloat, _ height: CGFloat, dark: Bool = true) throws {
            let host = NSHostingView(rootView: view.frame(width: width, height: height).background(Theme.window))
            host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            host.frame = NSRect(x: 0, y: 0, width: width, height: height)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            window.appearance = host.appearance
            for _ in 0..<5 { host.layoutSubtreeIfNeeded(); RunLoop.main.run(until: .now + 0.02) }
            let picture = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: picture)
            try picture.representation(using: .png, properties: [:])!.write(to: URL(filePath: folder).appending(path: name + ".png"))
        }
        let shell = ShellModel(demo)
        try save("overview", MainWindow(dashboard: demo), 797, 858)
        try save("overview-light", MainWindow(dashboard: demo), 797, 858, dark: false)
        try save("overview-small", MainWindow(dashboard: demo), 549, 558)
        try save("claude", ToolPage(shell: shell, id: "Claude"), 797, 858)
        try save("claude-small", ToolPage(shell: shell, id: "Claude"), 549, 558)
        try save("muse", ToolPage(shell: shell, id: "Muse"), 797, 858, dark: false)
        let activity = demo.activity()!
        try save("tip", ActivityTip(day: activity.days[78], named: true).padding(20), 300, 140)
    }
}
