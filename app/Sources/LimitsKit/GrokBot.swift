import Foundation

enum GrokBot {
    static func parse(_ text: String, now: Date = .now) throws -> Reading {
        let data = try JSON(text)
        if data["error"].string == "Unauthorized" { throw Failure.login }
        let included = data["includedLimitZero"].bool.map { !$0 } ?? data["hasNonZeroIncludedLimit"].bool
        if included != true, let end = try data["sandTrialExpiresAt"].date(milliseconds: true), end > now {
            return try Reading([Window("Included", data["usagePercent"].left, nil)], at: now)
        }
        if included == false { throw Failure.unavailable }
        return try Reading([Window("Included", data["usagePercent"].left,
                                   data["nextResetTimestampUtc"].date(milliseconds: true))], at: now)
    }
}
