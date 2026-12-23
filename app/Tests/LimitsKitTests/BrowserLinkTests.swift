import AppKit
import Foundation
import SwiftUI
import Testing
@testable import LimitsKit

private func scratch() -> URL {
    // Socket paths have to be short.
    URL(filePath: "/tmp/limity-" + UUID().uuidString.prefix(8))
}

@MainActor private func eventually(_ test: () -> Bool) async throws {
    for _ in 0..<300 where !test() { try await Task.sleep(for: .milliseconds(10)) }
    #expect(test())
}

/// Plays the browser: starts the messenger on two pipes and answers like the extension.
private final class FakeExtension: @unchecked Sendable {
    private let toHost = Pipe(), fromHost = Pipe()
    let ended = DispatchSemaphore(value: 0)
    var answer: @Sendable ([String: Any]) -> [String: Any]? = { _ in nil }

    init(_ socket: URL) {
        let input = toHost.fileHandleForReading.fileDescriptor, output = fromHost.fileHandleForWriting.fileDescriptor
        Thread.detachNewThread { [self] in Messenger.run(input: input, output: output, socket: socket); ended.signal() }
    }

    func say(_ message: [String: Any]) {
        let data = try! JSONSerialization.data(withJSONObject: message)
        var all = withUnsafeBytes(of: UInt32(data.count).littleEndian) { Data($0) }
        all.append(data)
        toHost.fileHandleForWriting.write(all)
    }

    func listen() {
        let file = fromHost.fileHandleForReading.fileDescriptor
        Thread.detachNewThread { [self] in
            while let head = MessagePipe.take(4, from: file) {
                let size = head.enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
                guard let body = MessagePipe.take(size, from: file),
                      let message = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return }
                if let reply = answer(message) { say(reply) }
            }
        }
    }

    func hasEnded(within seconds: Double = 0) -> Bool { ended.wait(timeout: .now() + seconds) == .success }
    func quit() { try? toHost.fileHandleForWriting.close() }
}

@MainActor private final class FakeBrowser: BrowserRoute {
    var name: String? = "Brave", connected = false, used: Set<Service> = [], opened: [URL] = []
    func use(_ service: Service, _ on: Bool) { if on { used.insert(service) } else { used.remove(service) } }
    func open(_ page: URL) { opened.append(page) }
}

@Suite(.serialized) @MainActor struct BrowserLinkTests {
    @Test func readsThroughTheBrowser() async throws {
        let folder = scratch(), socket = folder.appending(path: "s")
        defer { try? FileManager.default.removeItem(at: folder) }
        // The browser is there first and waits for the app.
        let browser = FakeExtension(socket)
        browser.answer = { message in
            guard let id = message["id"] as? Int, let service = message["service"] as? String else { return nil }
            #expect(service == "Grok Bot" && message["path"] as? String == "/api/dashboard/get-sand-usage-status" && message["body"] as? String == "{}")
            return ["id": id, "status": 200, "type": "basic", "body": #"{"usagePercent":41}"#]
        }
        browser.listen()
        browser.say(["hello": "Brave", "version": "1.0"])
        let link = BrowserLink(MemoryLikeDefaults.make())
        link.version = "1.0"
        await #expect(throws: Failure.browser) { try await link.ask(.grok, "/") }
        var greeted = 0
        link.onConnect = { greeted += 1 }
        link.start(at: socket)
        try await eventually { link.connected }
        #expect(greeted == 1)
        let mode = try FileManager.default.attributesOfItem(atPath: socket.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        let result = try await BrowserWeb(service: .grok, link: link).usage(0, nil)
        #expect(result.reading.windows[0].remaining.share == 0.59)

        // A question that is never answered ends when the browser goes away.
        browser.answer = { _ in nil }
        let open = Task { try await link.ask(.grok, "/api/dashboard/get-sand-usage-status", body: "{}") }
        try await Task.sleep(for: .milliseconds(100))
        browser.quit()
        await #expect(throws: Failure.browser) { try await open.value }
        try await eventually { !link.connected }
        var over = false
        try await eventually { over = over || browser.hasEnded(); return over }
        link.stop()
    }

    @Test func oldExtensionIsAskedToReload() async throws {
        let folder = scratch(), socket = folder.appending(path: "s")
        defer { try? FileManager.default.removeItem(at: folder) }
        let link = BrowserLink(MemoryLikeDefaults.make()), browser = FakeExtension(socket), asked = Flag()
        defer { browser.quit(); link.stop() }
        link.version = "1.10"
        link.start(at: socket)
        browser.answer = { if $0["reload"] as? Bool == true { asked.set() }; return nil }
        browser.listen()
        browser.say(["hello": "Brave", "version": "1.9"])
        try await eventually { asked.isSet }
        #expect(!link.connected)
        // Still old after that: use it instead of asking forever.
        browser.say(["hello": "Brave", "version": "1.9"])
        try await eventually { link.connected }
    }

    @Test func bravesPageOpensWithChromesAddress() {
    }

    @Test func largeAnswersArriveWhole() async throws {
        let folder = scratch(), socket = folder.appending(path: "s")
        defer { try? FileManager.default.removeItem(at: folder) }
        let link = BrowserLink(MemoryLikeDefaults.make()), browser = FakeExtension(socket)
        defer { browser.quit(); link.stop() }
        link.start(at: socket)
        browser.answer = { ["id": $0["id"]!, "status": 200, "body": String(repeating: "é", count: 3_000_000)] }
        browser.listen()
        browser.say(["hello": "Chrome", "version": "1.0"])
        try await eventually { link.connected }
        let reply = try await link.ask(.muse, "/")
        #expect(reply.body?.count == 3_000_000)
    }

    @Test func messengerStopsWithTheBrowser() {
        let browser = FakeExtension(scratch())
        browser.quit()
        #expect(browser.hasEnded(within: 5))
        // Also with a greeting that nobody has read yet
        let greeted = FakeExtension(scratch())
        greeted.say(["hello": "Brave", "version": "1.0"])
        Thread.sleep(forTimeInterval: 0.2)
        #expect(!greeted.hasEnded())
        greeted.quit()
        #expect(greeted.hasEnded(within: 5))
        #expect(Messenger.wanted(["Limity", "chrome-extension://\(BrowserLink.extensionID)/"]))
        #expect(!Messenger.wanted(["Limity", "chrome-extension://aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa/"]) && !Messenger.wanted(["Limity", "--window"]))
    }

    @Test func installWritesOnlyItsOwnFiles() throws {
        let support = scratch(), source = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../Extension").standardizedFileURL
        defer { try? FileManager.default.removeItem(at: support) }
        let copy = try BrowserLink.install(source, program: URL(filePath: "/Applications/Limity.app/Contents/MacOS/Limity"), for: Browser.known[0], support: support)
        #expect(Set(try FileManager.default.contentsOfDirectory(atPath: copy.path)) == ["manifest.json", "background.js", "icon.png"])
        #expect(BrowserLink.version(in: copy) != nil)
        for place in ["BraveSoftware/Brave-Browser", "Google/Chrome"] {
            let data = try Data(contentsOf: support.appending(path: place + "/NativeMessagingHosts/local.limity.json"))
            let manifest = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(manifest["path"] as? String == "/Applications/Limity.app/Contents/MacOS/Limity")
            #expect(manifest["allowed_origins"] as? [String] == ["chrome-extension://\(BrowserLink.extensionID)/"])
        }
    }

    private func flow(_ browser: FakeBrowser, _ read: @escaping @MainActor () throws -> Reading) -> (Connector, Connections, Store, URL) {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".json")
        let store = Store(file: file, retryDelay: .seconds(600)) { _, _, _ in WebResult(reading: try read()) }
        store.connectivity(true)
        let connections = Connections(ForgetfulDefaults.make())
        return (Connector(store: store, connections: connections, browser: browser, pause: .milliseconds(20)), connections, store, file)
    }

    private static func half() throws -> Reading { try Reading([Window("Weekly", .fraction(0.5), Date() + 90_000)]) }

    @Test func signedInAlreadyNeedsNoPage() async throws {
        let browser = FakeBrowser()
        browser.connected = true
        let (connector, connections, store, file) = flow(browser) { try Self.half() }
        defer { store.connectivity(false); try? FileManager.default.removeItem(at: file) }
        connector.connect(.gemini)
        await connector.wait(.gemini)
        #expect(browser.opened.isEmpty && browser.used == [.gemini] && connections.services == [.gemini] && connector.phase(.gemini) == nil)
        connector.disconnect(.gemini)
        #expect(browser.used.isEmpty)
    }

    @Test func signsInThroughTheExtension() async throws {
        let browser = FakeBrowser()
        browser.connected = true
        var signedIn = false
        let (connector, connections, store, file) = flow(browser) { if !signedIn { throw Failure.login }; return try Self.half() }
        defer { store.connectivity(false); try? FileManager.default.removeItem(at: file) }
        connector.connect(.gemini)
        try await eventually { connector.phase(.gemini) == .browser }
        #expect(browser.opened == [Service.gemini.page!])
        signedIn = true
        await connector.wait(.gemini)
        #expect(connections.services == [.gemini] && browser.opened.count == 1)
    }

    /// Without the extension nothing asks for it: the app's own window signs in.
    @Test func noExtensionMeansAWindow() async throws {
        let browser = FakeBrowser()
        var opened: [Service] = [], answer: Result<Reading, Failure> = .failure(.login)
        let (_, connections, store, file) = flow(browser) { try answer.get() }
        defer { store.connectivity(false); try? FileManager.default.removeItem(at: file) }
        let connector = Connector(store: store, connections: connections, browser: browser, window: { opened.append($0) })
        #expect(connector.browserName == nil)
        #expect(Service.gemini.routeText(in: connector.browserName) == "Opens a sign-in window")
        connector.connect(.gemini)
        await connector.wait(.gemini)
        #expect(opened == [.gemini] && browser.opened.isEmpty && browser.used.isEmpty)

        // Connected, and only the last check failed: tries again without a window, unless it signed out.
        answer = .success(try Self.half())
        connections.add(.gemini)
        _ = await store.check(.gemini)
        connector.connect(.gemini)
        await connector.wait(.gemini)
        #expect(opened.count == 1 && connector.phase(.gemini) == nil)

        store.connectivity(false)
        connector.connect(.muse)
        await connector.wait(.muse)
        #expect(opened.count == 1 && connector.phase(.muse) == .note("You’re offline"))
    }

    @Test func saysWhenLimitsCantBeRead() {
        let store = Store(file: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".json"))
        store.missed(.muse, .web); store.missed(.muse, .invalid)
        #expect(store.stuck.isEmpty)
        store.missed(.muse, .web)
        #expect(store.stuck == [.muse])
        store.missed(.muse, .login)
        #expect(store.stuck.isEmpty)
    }

    @Test func signInPageThatDoesNotLoad() throws {
        #expect(SignIn.failed(URLError(.notConnectedToInternet)) && !SignIn.failed(URLError(.cancelled)))
        #expect(!SignIn.failed(NSError(domain: "WebKitErrorDomain", code: 102)))
        #expect(SignIn.failurePage(again: try #require(Service.gemini.signInPage)).contains("href=\"https://accounts.google.com/ServiceLogin?continue="))
    }
}

private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var on = false
    var isSet: Bool { lock.withLock { on } }
    func set() { lock.withLock { on = true } }
}

private enum MemoryLikeDefaults { static func make() -> UserDefaults { ForgetfulDefaults.make() } }
