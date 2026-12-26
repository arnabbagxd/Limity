import Foundation

enum Duet {
    private struct Usage: Decodable {
        let maple_sundial: Offer?
        let cedar_ember: Entry<Resets>?
    }
    private struct Offer: Decodable {
        let started: Bool
        let ends_at, resets_at: Timestamp?
        let remaining_dollars, limit_dollars: Double?
        let daily_remaining_dollars, daily_limit_dollars: Double?
        let daily_resets_at: Timestamp?

        // Only some accounts have a daily cap, so a missing or odd one never hides the weekly credit.
        var daily: Window? {
            guard let left = daily_remaining_dollars, let limit = daily_limit_dollars else { return nil }
            return try? Window(Window.daily, .dollars(left: left, limit: limit), daily_resets_at?.date)
        }
    }
    private struct Resets: Decodable {
        struct Detail: Decodable {
            let paused: Bool
            let resets_left: Int
            let resets_total: Int?
            let starts_at, ends_at: Timestamp?
        }
        let eligible: Bool
        let grants: [Entry<Detail>]

        var grantsToTrack: [Grant] {
            guard eligible else { return [] }
            return grants.compactMap { entry in
                guard let item = entry.value, !item.paused, item.resets_left > 0,
                      item.resets_left <= (item.resets_total ?? Int.max),
                      (item.starts_at?.date ?? .distantPast) < (item.ends_at?.date ?? .distantFuture)
                else { return nil }
                return Grant(count: item.resets_left, start: item.starts_at?.date, end: item.ends_at?.date)
            }
        }
    }

    @MainActor static func read(now: Date = .now, _ fetch: (String) async throws -> String) async throws -> Reading {
        let orgs = try JSON(await fetch("/api/organizations")).array
        var issue = Failure.invalid
        var fallback: Reading?
        for org in orgs {
            guard let id = org["uuid"].string, UUID(uuidString: id) != nil else { continue }
            do {
                let reading = try parse(await fetch("/api/organizations/\(id)/usage"), now: now)
                if !reading.windows.isEmpty { return reading }
                if fallback == nil || reading.extras?.bank(at: reading.observedAt) != nil { fallback = reading }
            } catch Failure.invalid { continue }
            catch Failure.web { issue = .web }
        }
        if let fallback { return fallback }
        throw issue
    }

    static func parse(_ body: String, now: Date = .now) throws -> Reading {
        guard let data = try? JSONDecoder().decode(Usage.self, from: Data(body.utf8)) else { throw Failure.invalid }
        let grants = data.cedar_ember?.value?.grantsToTrack ?? []
        guard let offer = data.maple_sundial, offer.started, (offer.ends_at?.date ?? .distantFuture) > now else {
            return try Reading([], at: now, extras: .duet(end: nil, grants: grants))
        }
        guard let left = offer.remaining_dollars, let limit = offer.limit_dollars else { throw Failure.invalid }
        let window = try Window("Credit", .dollars(left: left, limit: limit), offer.resets_at?.date)
        return try Reading([window] + [offer.daily].compactMap(\.self), at: now, extras: .duet(end: offer.ends_at?.date, grants: grants))
    }
}

enum Claude {
    static func signedOut(_ text: String) -> Bool {
        text.localizedCaseInsensitiveContains("not logged in") || text.contains("/login")
            || (try? JSON(text))?["loggedIn"].bool == false
    }

    @MainActor static func read(_ run: ([String]) async throws -> String) async throws -> Reading {
        let output = try await run(["-p", "/usage", "--no-session-persistence", "--strict-mcp-config", "--setting-sources", ""])
        do { return try parse(output) } catch Failure.invalid {
            // Signed out, Claude Code shows a cost summary without limits and reports no error. Only its status tells.
            do { if signedOut(try await run(["auth", "status"])) { throw Failure.login } }
            catch Failure.login { throw Failure.login }
            catch is CancellationError { throw CancellationError() }
            catch {}
            throw Failure.invalid
        }
    }

    static func parse(_ text: String, now: Date = .now) throws -> Reading {
        if signedOut(text) {
            throw Failure.login
        }
        let pattern = #/^Current (session|week(?: \(([^)]+)\))?):\s*(-?\d+(?:\.\d+)?)% used\b(?:.*?\bresets ([A-Za-z]{3} \d{1,2})(?:, (\d{4}))? at (\d{1,2}(?::\d{2})?[ap]m) \(([^)]+)\))?/#
        var rows = [Window]()
        for line in text.split(whereSeparator: \.isNewline) {
            guard let m = line.firstMatch(of: pattern) else { continue }
            guard let used = Double(m.3) else { throw Failure.invalid }
            let model = m.2.map(String.init) ?? "all models"
            let name = m.1 == "session" ? "5 hours" : model == "all models" ? "Weekly" : model
            guard let day = m.4, let time = m.6, let place = m.7 else {
                // A window that has not started yet has no reset date. A date we cannot read is an error.
                if line.contains("resets") { throw Failure.invalid }
                rows.append(try Window(name, .usedPercent(used), nil))
                continue
            }
            guard let zone = TimeZone(identifier: String(place)) else { throw Failure.invalid }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = zone
            formatter.dateFormat = time.contains(":") ? "yyyy MMM d h:mma" : "yyyy MMM d ha"
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = zone
            formatter.calendar = calendar
            // Claude Code only names the year when it isn't this one.
            let year = calendar.component(.year, from: now)
            let years = m.5.flatMap { Int($0) }.map { $0...$0 } ?? year-1...year+1
            let dates = years.compactMap { formatter.date(from: "\($0) \(day) \(time)") }
            guard let reset = dates.min(by: { abs($0.timeIntervalSince(now)) < abs($1.timeIntervalSince(now)) })
            else { throw Failure.invalid }
            rows.append(try Window(name, .usedPercent(used), reset))
        }
        return try Reading(rows, at: now)
    }
}
