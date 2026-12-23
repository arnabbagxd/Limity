import Foundation

// UsagePageQuery and deferred response handling adapted from CodexBar (THIRD_PARTY.md).
enum Gemini {
    static func path(_ index: Int) -> String {
        let signature = "2/5lDNmBrHIZkSoin7wYb4bP/STTnKMgWgTsrorauoKeg="
        let variables = #"{"g1Request":{"entrypoints":["GEMINI_USAGE_SETTINGS_UPGRADE_BANNER"]},"workspaceRequest":{"recommendationsForSurfaceRequests":[]},"includeUsageLimits":true}"#
        func encode(_ value: String) -> String { value.addingPercentEncoding(withAllowedCharacters: .alphanumerics)! }
        return "/u/\(index)/_/BardChatUi/graphql/schemas/GEMINI_WEB_GRAPHQL/executeQuery"
            + "?query_signature=\(encode(signature))&variables=\(encode(variables))"
    }

    static func parse(_ text: String) throws -> Reading {
        var body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if body.hasPrefix("<") { throw Failure.login }
        if body.hasPrefix(")]}'") { body.removeFirst(4) }
        var denied = false
        for entry in try JSON(body).array {
            let viewer = entry["data"]["viewer"]
            let limits = viewer["if_can_see_usage_limits"]
            func unauthorized(_ path: [String]) -> Bool {
                let errors = entry["errors"].array.filter {
                    let actual = $0["path"].array.map(\.string)
                    return path.count == 2 ? actual.starts(with: path.map(Optional.some)) : actual == path
                }
                return !errors.isEmpty && errors.allSatisfy {
                    let code = try? $0["extensions"]["status"]["code"].number
                    return code == 7 || code == 16
                }
            }
            let nested = limits["rpcs"]["getUsageInfo"]
            let usage = nested.absent ? viewer["rpcs"]["getUsageInfo"] : nested
            if usage.absent {
                if viewer.null || (limits.null && unauthorized(["viewer", "if_can_see_usage_limits"])) { denied = true }
                continue
            }
            if usage.null {
                let path = nested.absent ? ["viewer"] : ["viewer", "if_can_see_usage_limits"]
                throw unauthorized(path + ["rpcs", "getUsageInfo"]) ? Failure.login : Failure.invalid
            }
            guard usage["pools"].isArray else { throw Failure.invalid }
            let pools = usage["pools"].array
            if pools.isEmpty { throw Failure.unavailable }
            return try Reading([("GXU_FIVE_HOURLY", "5 hours"), ("GXU_WEEKLY", "Weekly")].compactMap { type, name in
                guard let pool = pools.first(where: { $0["poolType"].string == type }) else { return nil }
                let used = try pool["percentageUsed"].number
                return try Window(name, .fraction(1 - min(1, used)), pool["gxu"]["windowRefreshesAt"].date())
            })
        }
        throw denied ? Failure.login : Failure.invalid
    }
}
