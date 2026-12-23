import Foundation

// Settings chunk discovery and Flight parsing adapted from CodexBar (THIRD_PARTY.md).
enum Muse {
    static func signedOut(_ text: String) -> Bool {
        text.replacing(/\\+"/, with: "\"").contains(#""prelude":{"user":{"kind":"loggedOut""#)
    }

    /// JavaScript: whether the page on screen belongs to someone who is signed in.
    static let signedIn = #"""
        (() => {
          const user = [...document.scripts].map(s => s.text).join('').match(/user\\*":\{\\*"kind\\*":\\*"(\w+)/);
          return !!user && user[1] !== 'loggedOut';
        })()
        """#

    static func parse(_ text: String) throws -> Reading {
        if signedOut(text) { throw Failure.login }
        for line in text.split(separator: "\n") {
            guard let m = line.firstMatch(of: /^[0-9a-f]+:(\{.*\})\s*$/),
                  let row = try? JSON(String(m.1)), row["success"].bool == true else { continue }
            let usage = row["subscription"]["usage"]
            return try Reading([Window("Weekly", usage["percentUsed"].left, usage["resetsAt"].date())])
        }
        throw Failure.invalid
    }

    static func chunks(_ text: String, limit: Int) -> [String] {
        var seen = Set<String>()
        var paths = [String]()
        for match in text.matches(of: /static\/(?:immutable\/)?chunks\/[\w~.-]+\.js/) {
            let path = "/_next/" + match.output
            if seen.insert(path).inserted { paths.append(path) }
            if paths.count == limit { break }
        }
        return paths
    }

    static func loader(_ text: String) throws -> String? {
        guard let module = text.firstMatch(of: /\.A\((\d+)\)\.then\(\(\{[^}]*Settings/)?.1 else { return nil }
        let regex = try Regex(#"[,\{\[]\#(module),\w+=>\{\w+\.v\(\w+=>Promise\.all\(\[([^\]]*)"#)
        guard let files = text.firstMatch(of: regex)?[1].substring else { return nil }
        return String(files)
    }

    static func action(_ text: String) -> String? {
        text.firstMatch(of: /"([0-9a-f]{40,128})",[^"]{0,200}"fetchSubscriptionAction"/).map { String($0.1) }
    }

    @MainActor static func discover(_ web: some WebSource) async throws -> String {
        let page = try await web.fetch("/")
        if signedOut(page) { throw Failure.login }
        var paths = chunks(page, limit: 400)[...]
        var text = ""
        while !paths.isEmpty {
            let part = try await web.batch(Array(paths.prefix(8)))
            // Usually near the end of the page's own code. Older pages kept it with the settings, which load later.
            if let id = action(part) { return id }
            text += part
            paths = paths.dropFirst(8)
            guard text.utf8.count <= 24 * 1024 * 1024 else { throw Failure.invalid }
            if let files = try loader(text) {
                var settings = chunks(files, limit: 32)[...]
                while !settings.isEmpty {
                    if let id = action(try await web.batch(Array(settings.prefix(8)))) { return id }
                    settings = settings.dropFirst(8)
                }
                text = ""
            }
        }
        throw Failure.invalid
    }
}
