import SwiftUI

/// A tool people can add by name. The list is in LibraryData.swift, made by scripts/make-library.py.
struct LibraryTool: Identifiable, Sendable {
    enum Category: String, CaseIterable, Sendable {
        case chat, coding, writing, images, video, audio, meetings, research, design, automation, productivity
    }

    /// How often the limit usually starts again. `credits` is a balance that doesn't reset.
    /// With several limits, this is the shortest one.
    enum Limit: String, Sendable { case hours, daily, weekly, monthly, credits, unknown }

    let id: String
    let name: String
    /// Old names, the maker, and common misspellings.
    let otherNames: [String]
    let category: Category
    let website: String
    /// The page that shows usage or billing. Nil when the maker's own pages don't name one.
    let usagePage: String?
    let limit: Limit
}

enum Library {
    /// Most used first.
    static let tools: [LibraryTool] = LibraryData.tools

    static func tool(_ id: String) -> LibraryTool? { tools.first { $0.id == id } }

    /// Best match first. Ignores case, spaces, dots and accents, and allows a small typo.
    static func search(_ text: String, limit: Int = 6) -> [LibraryTool] {
        let query = fold(text)
        guard !query.isEmpty else { return [] }
        let found = zip(tools, keys).enumerated().compactMap { rank, entry in
            score(query, entry.1).map { (tool: entry.0, score: $0, rank: rank) }
        }
        return found.sorted { ($0.score, $0.rank) < ($1.score, $1.rank) }.prefix(max(0, limit)).map(\.tool)
    }

    /// Whether two names differ only in case, spaces, dots or accents
    static func same(_ a: String, _ b: String) -> Bool { fold(a) == fold(b) }

    /// The other name that made a search find this tool. Nil when its own name fits, or for a misspelling of it.
    static func otherName(_ text: String, of tool: LibraryTool) -> String? {
        let query = fold(text), name = fold(tool.name)
        guard !query.isEmpty, !name.contains(query) else { return nil }
        return tool.otherNames.first { fold($0).hasPrefix(query) && distance(fold($0), name) > 2 && !fold($0).contains(name) }
    }

    /// The folded name, then the folded other names, for each tool.
    private static let keys: [[String]] = tools.map { ([$0.name] + $0.otherNames).map(fold) }

    private static func fold(_ text: String) -> String {
        String(text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .unicodeScalars.filter(CharacterSet.alphanumerics.contains))
    }

    /// Lower is better. Nil means no match.
    private static func score(_ query: String, _ names: [String]) -> Int? {
        names.enumerated().compactMap { index, name in
            let other = index == 0 ? 0 : 1
            if name == query { return other }
            if name.hasPrefix(query) { return 2 + other }
            if query.count > 1, name.contains(query) { return 4 + other }
            // Compared with the start of the name too, so a typo is forgiven while still typing.
            let allowed = query.count < 4 ? 0 : query.count < 8 ? 1 : 2
            guard allowed > 0, query.first == name.first else { return nil }
            let typos = min(distance(query, name), distance(query, String(name.prefix(query.count))))
            return typos <= allowed ? 6 + typos * 2 + other : nil
        }.min()
    }

    /// Edits between two words, counting two swapped letters as one.
    private static func distance(_ a: String, _ b: String) -> Int {
        let a = Array(a), b = Array(b)
        var before: [Int] = [], row = Array(0...b.count)
        for i in a.indices {
            var next = [i + 1]
            for j in b.indices {
                var best = min(row[j + 1] + 1, next[j] + 1, row[j] + (a[i] == b[j] ? 0 : 1))
                if i > 0, j > 0, a[i] == b[j - 1], a[i - 1] == b[j] { best = min(best, before[j - 1] + 1) }
                next.append(best)
            }
            (before, row) = (row, next)
        }
        return row[b.count]
    }
}

/// Library logos in a 24 by 24 box, read when first shown and then kept.
@MainActor enum LibraryLogo {
    struct Drawing { let path: Path, evenOdd: Bool }

    private static var cache: [String: Drawing] = [:]

    static func drawing(_ id: String) -> Drawing? {
        if let known = cache[id] { return known }
        guard let made = make(id) else { return nil }
        cache[id] = made
        return made
    }

    private static func make(_ id: String) -> Drawing? {
        // Tools the app reads itself keep the logo they have everywhere else.
        if let service = Library.tool(id)?.service {
            // Wide ones are made a little smaller, to the 23 the other library logos use.
            let box = LogoShape(service: service).path(in: CGRect(x: 0, y: 0, width: 20, height: 20)).cgPath.boundingBoxOfPath
            let side = 20 * min(1.2, 23 / max(box.width, box.height)), edge = (24 - side) / 2
            return Drawing(path: LogoShape(service: service).path(in: CGRect(x: 0, y: 0, width: side, height: side))
                .offsetBy(dx: edge, dy: edge), evenOdd: true)
        }
        guard let data = LibraryData.logos[id], let path = SVGPath.parse(String(data.dropFirst())) else { return nil }
        return Drawing(path: path, evenOdd: data.hasPrefix("e"))
    }
}

/// The logo of a library tool, or the first letter of its name in a tile.
struct LibraryMark: View {
    let tool: LibraryTool?
    let name: String
    var size: CGFloat = 20
    var color: Color

    init(tool: LibraryTool?, name: String, size: CGFloat = 20, color: Color = Theme.primary) {
        self.tool = tool
        self.name = name
        self.size = size
        self.color = color
    }

    var body: some View {
        Group {
            if let tool, let logo = LibraryLogo.drawing(tool.id) {
                logo.path.applying(.init(scaleX: size / 24, y: size / 24))
                    .fill(color, style: FillStyle(eoFill: logo.evenOdd))
            } else {
                Text(letter)
                    .font(.system(size: size * 0.55, weight: .medium))
                    .foregroundStyle(color)
                    .frame(width: size, height: size)
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.lineStrong))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }

    private var letter: String {
        name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "?"
    }
}
