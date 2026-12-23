import AppKit
import Observation

/// A browser the Limity extension can run in.
struct Browser: Equatable {
    let name: String, app: String, scheme: String
    /// Where this browser looks for apps that extensions may talk to, inside Application Support
    let hosts: [String]

    static let known = [
        // Some Brave versions look in Chrome's folder.
        Browser(name: "Brave", app: "com.brave.Browser", scheme: "brave", hosts: ["BraveSoftware/Brave-Browser", "Google/Chrome"]),
        Browser(name: "Chrome", app: "com.google.Chrome", scheme: "chrome", hosts: ["Google/Chrome"]),
        Browser(name: "Edge", app: "com.microsoft.edgemac", scheme: "edge", hosts: ["Microsoft Edge"])
    ]

    /// The default browser, if the extension works in it
    static var standard: Browser? {
        guard let link = URL(string: "https://example.com"), let app = NSWorkspace.shared.urlForApplication(toOpen: link),
              let id = Bundle(url: app)?.bundleIdentifier else { return nil }
        return known.first { $0.app == id }
    }

    var extensionsPage: String { scheme + "://extensions" }
    /// Brave ignores its own address when another app opens it, but not Chrome's.
    var extensionsLink: URL? { URL(string: (scheme == "brave" ? "chrome" : scheme) + "://extensions/") }
}

/// Reads usage through the Limity extension in the person's own browser, so their sign-ins never leave it.
///
/// The browser starts this app's program once more as a messenger (`runMessenger`). That copy passes messages between
/// the extension and the socket here. macOS doesn't let apps read a browser's files, and this doesn't need to.
@MainActor @Observable final class BrowserLink {
    static let shared = BrowserLink()
    nonisolated static let host = "local.limity", extensionID = "pcdplahmbblihphigkmaiigbfpbjkofd"
    nonisolated static let folder = Status.file.deletingLastPathComponent()
    nonisolated static let socket = folder.appending(path: "browser.sock")

    struct Reply: Decodable { var id: Int?; var status: Int?; var type: String?; var body: String?; var hello: String?; var version: String? }
    private struct Request: Encodable { let id: Int; let service, path: String; let body, action: String? }
    private final class Line {
        let pipe: MessagePipe
        var name = ""
        init(_ pipe: MessagePipe) { self.pipe = pipe }
    }

    private var lines: [ObjectIdentifier: Line] = [:]
    /// Services read through the browser instead of the app's own web window
    private(set) var services: Set<Service> { didSet { defaults.set(services.map(\.rawValue).sorted(), forKey: "inBrowser") } }
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var waiting: [Int: (line: ObjectIdentifier, reply: CheckedContinuation<Reply, Error>)] = [:]
    @ObservationIgnored private var lastID = 0
    /// Browsers already asked to load the new extension files
    @ObservationIgnored private var reloaded: Set<String> = []
    @ObservationIgnored private var server: SocketServer?
    /// The version of the extension that came with this app
    @ObservationIgnored var version: String?
    @ObservationIgnored var onConnect: () -> Void = {}

    init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        services = Set((defaults.stringArray(forKey: "inBrowser") ?? []).compactMap(Service.init))
    }

    var connected: Bool { lines.values.contains { !$0.name.isEmpty } }
    func uses(_ service: Service) -> Bool { services.contains(service) }
    func add(_ service: Service) { services.insert(service) }
    func remove(_ service: Service) { services.remove(service) }

    // MARK: Connection

    func start(at socket: URL = BrowserLink.socket) {
        guard server == nil else { return }
        server = SocketServer(socket) { [weak self] file in
            Task { @MainActor in self?.accept(file) }
        }
    }

    func stop() {
        server?.stop(); server = nil
        for line in lines.values { line.pipe.close() }
    }

    private func accept(_ file: Int32) {
        let pipe = MessagePipe(file), id = ObjectIdentifier(pipe)
        lines[id] = Line(pipe)
        pipe.read { [weak self] data in
            Task { @MainActor in self?.received(data, from: id) }
        } ended: { [weak self] in
            Task { @MainActor in self?.ended(id) }
        }
    }

    private func received(_ data: Data, from id: ObjectIdentifier) {
        guard let line = lines[id], let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return }
        if let name = reply.hello {
            // The browser keeps running the copy it loaded, so ask it to load the new files. Only once, because
            // browsers stop an extension that keeps reloading. If it's still old after that, use it as it is.
            if !reloaded.contains(name), let version, let old = reply.version, old.compare(version, options: .numeric) == .orderedAscending {
                reloaded.insert(name)
                line.pipe.send(Data(#"{"reload":true}"#.utf8))
                return
            }
            line.name = name
            lines[id] = line
            onConnect()
        } else if let number = reply.id, let entry = waiting[number], entry.line == id {
            waiting[number] = nil
            entry.reply.resume(returning: reply)
        }
    }

    private func ended(_ id: ObjectIdentifier) {
        lines[id] = nil
        for (number, entry) in waiting where entry.line == id { fail(number, .browser) }
    }

    private func fail(_ number: Int, _ issue: Failure) {
        waiting.removeValue(forKey: number)?.reply.resume(throwing: issue)
    }

    func ask(_ service: Service, _ path: String, body: String? = nil, action: String? = nil, timeout: Duration = .seconds(40)) async throws -> Reply {
        let ready = lines.filter { !$0.value.name.isEmpty }, wanted = Browser.standard?.name
        guard let (id, line) = ready.first(where: { $0.value.name == wanted }) ?? ready.first else { throw Failure.browser }
        lastID += 1
        let number = lastID
        let message = try JSONEncoder().encode(Request(id: number, service: service.rawValue, path: path, body: body, action: action))
        let timer = Task { [weak self] in
            try await Task.sleep(for: timeout)
            self?.fail(number, .timeout)
        }
        defer { timer.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { reply in
                waiting[number] = (id, reply)
                line.pipe.send(message)
            }
        } onCancel: { Task { @MainActor [weak self] in self?.fail(number, .web) } }
    }

    // MARK: Setup

    /// Puts the extension where the person can drag it from, and tells the browser which program it may talk to.
    @discardableResult func install(for browser: Browser) throws -> URL {
        guard let source = Bundle.main.url(forResource: "Extension", withExtension: nil), let program = Bundle.main.executableURL
        else { throw Failure.missing }
        return try Self.install(source, program: program, for: browser, support: .applicationSupportDirectory)
    }

    /// The folder the browser loads the extension from
    static func copy(in support: URL = .applicationSupportDirectory) -> URL {
        support.appending(path: appName).appending(path: appName + " for browsers")
    }

    static func install(_ source: URL, program: URL, for browser: Browser, support: URL) throws -> URL {
        let files = FileManager.default
        let copy = copy(in: support)
        try files.createDirectory(at: copy, withIntermediateDirectories: true)
        // Replace file by file. The browser loads the extension from this folder, so it must not disappear.
        for file in try files.contentsOfDirectory(at: source, includingPropertiesForKeys: nil) {
            try Data(contentsOf: file).write(to: copy.appending(path: file.lastPathComponent), options: .atomic)
        }
        let manifest = try JSONSerialization.data(withJSONObject: [
            "name": host, "description": appName, "path": program.path, "type": "stdio",
            "allowed_origins": ["chrome-extension://\(extensionID)/"]
        ], options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
        for place in browser.hosts {
            let folder = support.appending(path: place).appending(path: "NativeMessagingHosts")
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            try manifest.write(to: folder.appending(path: host + ".json"), options: .atomic)
        }
        return copy
    }

    static func version(in folder: URL?) -> String? {
        guard let folder, let data = try? Data(contentsOf: folder.appending(path: "manifest.json")),
              let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return manifest["version"] as? String
    }
}

/// Reads one service through the extension.
@MainActor struct BrowserWeb: WebSource {
    let service: Service
    let link: BrowserLink

    func fetch(_ path: String, body: String?, action: String?) async throws -> String {
        let reply = try await link.ask(service, path, body: body, action: action)
        let text = reply.body ?? ""
        try Web.check(reply.status ?? 0, reply.type, text, action: action != nil, service: service)
        return text
    }

    func batch(_ paths: [String]) async throws -> String {
        try await withThrowingTaskGroup(of: (Int, String).self) { group in
            for (index, path) in paths.enumerated() {
                group.addTask {
                    do { return (index, try await fetch(path, body: nil, action: nil)) }
                    catch Failure.web { return (index, "") } // one missing script doesn't matter
                }
            }
            var parts = [Int: String]()
            for try await (index, text) in group { parts[index] = text }
            return paths.indices.compactMap { parts[$0] }.joined(separator: "\n")
        }
    }
}
