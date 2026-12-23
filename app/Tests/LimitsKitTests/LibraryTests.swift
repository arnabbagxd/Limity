import AppKit
import SwiftUI
import Testing
@testable import LimitsKit

@Suite struct LibraryTests {
    @Test func hundredToolsWithTheirOwnIds() {
        #expect(Library.tools.count == 100)
        #expect(Set(Library.tools.map(\.id)).count == 100)
        #expect(Set(Library.tools.map(\.name)).count == 100)
        #expect(Set(LibraryData.logos.keys).isSubset(of: Library.tools.map(\.id)))
        #expect(Library.tool("suno")?.name == "Suno")
        #expect(Library.tool("nothing") == nil)
    }

    @Test func linksAreSecure() {
        for link in Library.tools.flatMap({ [$0.website, $0.usagePage].compactMap { $0 } }) {
            let url = URL(string: link)
            #expect(url?.scheme == "https" && url?.host()?.contains(".") == true, "\(link)")
        }
    }

    @Test @MainActor func logosFillTheirBox() {
        for id in LibraryData.logos.keys { #expect(LibraryLogo.drawing(id) != nil, "\(id) can't be read") }
        for tool in Library.tools {
            guard let logo = LibraryLogo.drawing(tool.id) else { continue }
            let box = logo.path.cgPath.boundingBoxOfPath
            #expect(CGRect(x: 0, y: 0, width: 24, height: 24).contains(box), "\(tool.id) \(box)")
            #expect(max(box.width, box.height) > 17, "\(tool.id) \(box)")
            // Overlapping parts can cancel each other out, so check that something is really filled.
            let inked = (0..<48 * 48).count { (spot: Int) -> Bool in
                let x = Double(spot % 48) / 2 + 0.25, y = Double(spot / 48) / 2 + 0.25
                return logo.path.contains(CGPoint(x: x, y: y), eoFill: logo.evenOdd)
            }
            #expect(inked > 48 * 48 / 25, "\(tool.id) is nearly blank")
        }
    }

    @Test func everyNameFindsItsTool() {
        for tool in Library.tools {
            #expect(Library.search(tool.name).first?.id == tool.id, "\(tool.name)")
            for name in tool.otherNames {
                #expect(Library.search(name).contains { $0.id == tool.id }, "\(name) for \(tool.id)")
            }
        }
    }

    @Test(arguments: [
        ("  chat gpt ", "chatgpt"), ("CURSOR", "grok-build"), ("windsurf", "devin"), ("notebook lm", "gemini-notebook"),
        ("Pérplexity", "perplexity"), ("perplexty", "perplexity"), ("midjuorney", "midjourney"), ("elevenlab", "elevenlabs"),
        ("not", "notion"), ("freepik", "magnific"), ("le chat", "mistral"), ("gramarly", "grammarly"),
    ])
    func forgivingSearch(text: String, id: String) {
        #expect(Library.search(text).first?.id == id)
    }

    @Test func searchKnowsItsLimits() {
        #expect(Library.search("  ").isEmpty)
        #expect(Library.search("zzqxw").isEmpty)
        #expect(Library.search("a", limit: 3).count == 3)
        #expect(Library.search("a", limit: 0).isEmpty)
    }

    /// Set LIBRARY_SHEET to a folder to get every logo as a picture, and as SVG paths.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["LIBRARY_SHEET"] != nil))
    @MainActor func contactSheet() throws {
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["LIBRARY_SHEET"]!)
        for (name, look) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            for half in 0..<2 {
                let view = NSHostingView(rootView: LibrarySheet(tools: Array(Library.tools.dropFirst(half * 50).prefix(50))))
                view.appearance = NSAppearance(named: look)
                view.frame.size = view.fittingSize
                let window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
                window.appearance = view.appearance
                window.contentView = view
                view.layoutSubtreeIfNeeded()
                let image = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: image)
                try image.representation(using: .png, properties: [:])?.write(to: folder.appending(path: "sheet-\(name)-\(half).png"))
            }
        }
        let paths = Library.tools.map { tool -> [String: String] in
            let logo = LibraryLogo.drawing(tool.id)
            return ["id": tool.id, "name": tool.name, "category": tool.category.rawValue,
                    "d": logo.map { svg($0.path) } ?? "", "rule": logo?.evenOdd == true ? "evenodd" : "nonzero"]
        }
        try JSONEncoder().encode(paths).write(to: folder.appending(path: "logos.json"))
    }

    private func svg(_ path: Path) -> String {
        func p(_ points: CGPoint...) -> String { points.map { String(format: "%.2f %.2f", $0.x, $0.y) }.joined(separator: " ") }
        var out = ""
        path.forEach { part in
            switch part {
            case .move(let to): out += "M" + p(to)
            case .line(let to): out += "L" + p(to)
            case .quadCurve(let to, let c): out += "Q" + p(c, to)
            case .curve(let to, let c1, let c2): out += "C" + p(c1, c2, to)
            case .closeSubpath: out += "Z"
            }
        }
        return out
    }
}

private struct LibrarySheet: View {
    let tools: [LibraryTool]

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(112), spacing: 0), count: 10), spacing: 12) {
            ForEach(tools) { tool in
                VStack(spacing: 6) {
                    HStack(spacing: 10) {
                        LibraryMark(tool: tool, name: tool.name)
                        LibraryMark(tool: tool, name: tool.name, size: 40)
                    }
                    Text(tool.name).font(.system(size: 10)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
        }
        .padding(16).frame(width: 1152).background(Theme.window)
    }
}
