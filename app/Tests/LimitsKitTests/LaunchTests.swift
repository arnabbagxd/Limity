import Foundation
import Testing
import WebKit
@testable import LimitsKit

/// What someone new runs into: commands in unusual places, and leaving a tool again
@Suite @MainActor struct LaunchTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)

    @Test(arguments: [".local/bin", ".claude/local", ".volta/bin", ".bun/bin", "Library/pnpm", ".npm-global/bin", ".asdf/shims",
                      ".local/share/mise/shims", ".nvm/versions/node/v22.1.0/bin"])
    func findsCommands(_ place: String) throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let tool = "limity-test-tool", home = folder.path(percentEncoded: false)
        #expect(Command.find(tool, home: home) == nil)
        let bin = folder.appending(path: place)
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        #expect(FileManager.default.createFile(atPath: bin.appending(path: tool).path(percentEncoded: false), contents: Data(),
                                               attributes: [.posixPermissions: 0o755]))
        #expect(Command.find(tool, home: home)?.hasSuffix(place + "/" + tool) == true)
    }

    @Test func disconnectSignsOutFirst() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = Store(file: folder.appending(path: "status.json")) { _, _, _ in
            try WebResult(reading: Reading([Window("Weekly", .fraction(0.4), Date() + 9e4)]), account: 2)
        }
        let connections = Connections(ForgetfulDefaults.make())
        store.included = connections.contains
        store.connectivity(true)
        var steps: [String] = []
        let connector = Connector(store: store, connections: connections, signOut: {
            try? await Task.sleep(for: .milliseconds(50))
            steps.append("out " + $0.rawValue)
        }, window: { steps.append("in " + $0.rawValue) })
        connections.add(.gemini)
        _ = await store.check(.gemini)
        #expect(store.status.account == 2 && store.status.services[Service.gemini.rawValue] != nil)

        connector.disconnect(.gemini)
        connector.connect(.gemini)
        await connector.wait(.gemini)
        #expect(steps == ["out " + Service.gemini.rawValue, "in " + Service.gemini.rawValue])
        #expect(store.status.account == 0 && store.status.services[Service.gemini.rawValue] == nil)
    }

    @Test func aDisconnectedToolIsNotReadAgain() async throws {
        defer { try? FileManager.default.removeItem(at: folder) }
        var reads = 0
        let store = Store(file: folder.appending(path: "status.json")) { _, _, _ in
            reads += 1
            return try WebResult(reading: Reading([Window("5 hours", .fraction(0.4), Date() + 0.5)]))
        }
        let connections = Connections(ForgetfulDefaults.make())
        store.included = connections.contains
        store.connectivity(true)
        let connector = Connector(store: store, connections: connections)
        connections.add(.claude)
        _ = await store.check(.claude)
        connector.disconnect(.claude)
        await connector.wait(.claude)
        // Its limit resets now, which is when a connected tool is read again.
        try await Task.sleep(for: .seconds(3.5))
        #expect(reads == 1 && store.status.services.isEmpty)
    }

    @Test func everyWindowToolCanSignOut() {
        for service in Service.allCases where service.route == .window {
            let host = service.page?.host() ?? ""
            #expect(service.sites.contains { host == $0 || host.hasSuffix("." + $0) }, "\(service)")
        }
    }

    @Test func signingOutLeavesOtherToolsAlone() async throws {
        let store = WKWebsiteDataStore.nonPersistent(), cookies = store.httpCookieStore
        for domain in ["accounts.google.com", ".google.com", "claude.ai", "muse.ai", ".cursor.com", "authenticator.cursor.sh"] {
            await cookies.setCookie(try #require(HTTPCookie(properties: [.name: "session", .value: "x", .domain: domain, .path: "/"])))
        }
        await Service.signOut(.gemini, from: store)
        #expect(Set(await cookies.allCookies().map(\.domain)) == ["claude.ai", "muse.ai", ".cursor.com", "authenticator.cursor.sh"])
        await Service.signOut(.grok, from: store)
        #expect(Set(await cookies.allCookies().map(\.domain)) == ["claude.ai", "muse.ai"])
    }

    @Test func datesStayEnglish() {
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        #expect(WindowWords.updated(now - 300, now: now) == "Updated 5 minutes ago")
        #expect(Times.reset(now, zone: .gmt).hasPrefix("Wed 23 Dec, "))
    }
}
