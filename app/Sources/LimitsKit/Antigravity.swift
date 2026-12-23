import Foundation

enum Antigravity {
    static func signedOut(_ command: JSON) -> Bool {
        command["error"].string?.localizedCaseInsensitiveContains("login") == true
    }

    static func parse(_ text: String, now: Date = .now) throws -> Reading {
        let cmd = try JSON(text)["command"]
        if signedOut(cmd) { throw Failure.login }
        var groups = [[Window]]()
        for group in cmd["data"]["groups"].array {
            guard let name = group["name"].string, !name.isEmpty else { throw Failure.invalid }
            let short = name.localizedCaseInsensitiveContains("claude") ? "Claude and GPT"
                : name.localizedCaseInsensitiveContains("gemini") ? "Gemini" : name
            var rows = [Window]()
            for key in ["5h", "weekly"] {
                guard let bucket = group["buckets"].array.first(where: { $0["window"].string == key }) else { continue }
                rows.append(try Window("\(short) \(key == "5h" ? "5 hours" : "weekly")", .fraction(bucket["remaining_fraction"].number),
                                       bucket["reset_time"].date()))
            }
            groups.append(rows)
        }
        func weekly(_ rows: [Window]) -> Date { rows.first { !$0.short }?.resetsAt ?? .distantFuture }
        return try Reading(groups.sorted { weekly($0) < weekly($1) }.flatMap(\.self), at: now)
    }
}
