import AppKit
import Testing
import WebKit
@testable import LimitsKit

/// Muse's page: many code files, one of which names the request for the limits.
@MainActor private final class MusePages: WebSource {
    let service = Service.muse
    let page: String
    let files: [String: String]
    private(set) var asked = 0
    init(page: String, files: [String: String]) { self.page = page; self.files = files }
    func fetch(_ path: String, body: String?, action: String?) async throws -> String { page }
    func batch(_ paths: [String]) async throws -> String {
        asked += paths.count
        return paths.compactMap { files[$0] }.joined(separator: "\n")
    }
}

@Suite @MainActor struct MuseTests {
    private let id = String(repeating: "a", count: 42)
    private var code: String { "createServerReference(\"\(id)\",x.callServer,void 0,x.findSourceMapURL,\"fetchSubscriptionAction\")" }
    private func path(_ name: String) -> String { "static/immutable/chunks/\(name).js" }

    @Test func findsTheRequestNearTheEnd() async throws {
        let names = (0..<120).map { path("c\($0)") }
        var files = Dictionary(uniqueKeysWithValues: names.map { ("/_next/" + $0, "code") })
        files["/_next/" + names[113]] = code
        #expect(try await Muse.discover(MusePages(page: names.joined(separator: " "), files: files)) == id)
    }

    @Test func findsTheRequestWithTheSettings() async throws {
        let names = (0..<20).map { path("c\($0)") }, late = path("settings")
        var files = Dictionary(uniqueKeysWithValues: names.map { ("/_next/" + $0, "code") })
        files["/_next/" + names[3]] = "e.A(42).then(({preloadHatchSettingsData}),42,x=>{x.v(y=>Promise.all([\(late)])"
        files["/_next/" + late] = code
        #expect(try await Muse.discover(MusePages(page: names.joined(separator: " "), files: files)) == id)
        let without = MusePages(page: names.joined(separator: " "), files: [:])
        await #expect(throws: Failure.invalid) { try await Muse.discover(without) }
        #expect(without.asked == 20)
    }

    @Test func knowsWhoIsSignedIn() async throws {
        let view = WKWebView()
        for (kind, expected) in [("user", true), ("loggedOut", false)] {
            view.loadHTMLString(#"<script>self.f=["{\"prelude\":{\"user\":{\"kind\":\"\#(kind)\"}}}"]</script>"#, baseURL: nil)
            try await eventually { !view.isLoading }
            let answer = try await view.evaluateJavaScript(Muse.signedIn, contentWorld: .defaultClient) as? Bool
            #expect(answer == expected)
        }
    }

    private func eventually(_ done: () -> Bool) async throws {
        for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(50)) }
        #expect(done())
    }
}
