import Foundation
import Testing
@testable import LimitsKit

/// Keeps what would have been sent.
private actor Box {
    var sent: [Data] = []
    func add(_ data: Data) { sent.append(data) }
}

@Suite @MainActor struct UsageTests {
    private let box = Box(), prefs = Prefs.scratch()
    private let connections = Connections(UserDefaults(suiteName: "limits2.scratch." + UUID().uuidString)!)

    private func usage(_ version: String? = "2.3", key: String? = "key") -> Usage {
        Usage(prefs, connections: connections, key: key, version: version, homebrew: false, send: { [box] in await box.add($0) })
    }

    /// Everything sent so far, once the sending tasks have had their turn
    private func sent(_ count: Int) async throws -> [[String: Any]] {
        for _ in 0..<200 where await box.sent.count < count { try await Task.sleep(for: .milliseconds(5)) }
        try await Task.sleep(for: .milliseconds(30))
        return try await box.sent.map { try #require(JSONSerialization.jsonObject(with: $0) as? [String: Any]) }
    }
    private func names(_ count: Int) async throws -> [String] { try await sent(count).compactMap { $0["event"] as? String }.sorted() }

    @Test func sendsNothingBeforeSetup() async throws {
        #expect(prefs.shareUsage && !prefs.toldAboutUsage)
        let usage = usage()
        usage.checkIn()
        usage.record(.opened(.popover))
        #expect(try await names(0).isEmpty)
        prefs.toldAboutUsage = true
        usage.checkIn()
        #expect(try await names(2) == ["limity_active", "limity_installed"], "The first day still counts")
    }

    @Test func sendsNothingWhenOffOrWithoutAKey() async throws {
        prefs.toldAboutUsage = true
        for usage in [usage(key: nil), usage(nil)] { usage.checkIn(); usage.record(.connected(.claude)) }
        prefs.shareUsage = false
        usage().checkIn()
        usage().record(.connected(.claude))
        #expect(try await names(0).isEmpty)
    }

    @Test func countsOnceADayAndEachUpdate() async throws {
        prefs.toldAboutUsage = true
        let now = Date()
        usage().checkIn(now: now)
        usage().checkIn(now: now)
        #expect(try await names(2) == ["limity_active", "limity_installed"])
        usage("2.4").checkIn(now: now)
        usage("2.4").checkIn(now: now + 2 * 86_400)
        let all = try await sent(4)
        #expect(all.count == 4)
        let update = try #require(all.first { $0["event"] as? String == "limity_updated" }?["properties"] as? [String: Any])
        #expect(update["previous_version"] as? String == "2.3" && update["app_version"] as? String == "2.4")
        #expect(Set(all.compactMap { $0["distinct_id"] as? String }) == [prefs.usageID])
    }

    /// People who already had the app are not new installs.
    @Test func olderCopiesCountAsUpdates() async throws {
        prefs.welcomed = true
        usage().checkIn()
        #expect(try await names(2) == ["limity_active", "limity_updated"])
        let update = try #require(try await sent(2).first { $0["event"] as? String == "limity_updated" }?["properties"] as? [String: Any])
        #expect(update["previous_version"] as? String == "2.2 or earlier")
    }

    /// Turning it off in 3.0 still counts after an update.
    @Test func offStaysOffAfterAnUpdate() async throws {
        prefs.welcomed = true; prefs.shareUsage = false
        usage("3.0.1").checkIn()
        usage("3.0.1").record(.opened(.window))
        #expect(try await names(0).isEmpty)
    }

    /// A new property has to be added here on purpose.
    @Test func saysOnlyWhatWasPromised() async throws {
        prefs.toldAboutUsage = true
        connections.add(.codex)
        usage().record(.connected(.codex))
        let event = try #require(try await sent(1).first)
        #expect(Set(event.keys) == ["api_key", "event", "distinct_id", "timestamp", "properties"])
        let properties = try #require(event["properties"] as? [String: Any])
        #expect(Set(properties.keys) == ["app_version", "macos_version", "homebrew", "tools", "tool_count", "added_by_hand", "tool",
                                         "$process_person_profile", "$geoip_disable", "$ip", "$lib"])
        #expect(properties["tools"] as? [String] == ["ChatGPT"] && properties["tool"] as? String == "ChatGPT")
        #expect(properties["$ip"] as? String == "0.0.0.0" && properties["$process_person_profile"] as? Bool == false)
    }

    @Test func connectionsReportOnlyRealChanges() {
        var changes: [Bool] = []
        connections.changed = { changes.append($1) }
        connections.add(.claude); connections.add(.claude)
        connections.remove(.claude); connections.remove(.claude)
        #expect(changes == [true, false])
        // A second account is the same tool.
        connections.add(Account(.muse)); connections.add(Account(.muse, 2))
        connections.remove(Account(.muse)); connections.remove(Account(.muse, 2))
        #expect(changes == [true, false, true, false])
    }
}
