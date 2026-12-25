import AppKit
import CryptoKit
import Observation
import os

/// A published version of the app, as GitHub describes it.
struct Release: Equatable, Sendable {
    static let project = "https://github.com/arnabbagxd/Limity/"
    static let latest = URL(string: "https://api.github.com/repos/arnabbagxd/Limity/releases/latest")!

    var version: String
    /// What changed, one short line each
    var notes: [String]
    var page: URL
    var installer: URL
    var sha256: String

    /// Nil unless everything needed to install it safely is there.
    init?(_ data: Data) {
        struct Answer: Decodable {
            struct Asset: Decodable { let name: String, digest: String?, browser_download_url: String }
            let tag_name: String, body: String?, assets: [Asset]
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { return nil }
        let version = answer.tag_name.hasPrefix("v") ? String(answer.tag_name.dropFirst()) : answer.tag_name
        guard Self.numbers(version) != nil,
              let asset = answer.assets.first(where: { $0.name == "Limity-\(version).dmg" }),
              asset.browser_download_url.hasPrefix(Self.project + "releases/download/"),
              let installer = URL(string: asset.browser_download_url),
              let digest = asset.digest, digest.hasPrefix("sha256:"), digest.count == 71,
              let page = URL(string: Self.project + "releases/tag/" + answer.tag_name) else { return nil }
        self.init(version: version, notes: Self.notes(answer.body ?? ""), page: page, installer: installer, sha256: String(digest.dropFirst(7)))
    }

    init(version: String, notes: [String], page: URL, installer: URL, sha256: String) {
        self.version = version; self.notes = notes; self.page = page; self.installer = installer; self.sha256 = sha256
    }

    static func numbers(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = parts.compactMap { part in part.allSatisfy { ("0"..."9").contains($0) } ? Int(part) : nil }
        return (1...4).contains(parts.count) && numbers.count == parts.count ? numbers : nil
    }

    /// 2.10 is newer than 2.9, and 2.1 is the same as 2.1.0.
    static func isNewer(_ version: String, than current: String) -> Bool {
        guard var new = numbers(version), var old = numbers(current) else { return false }
        while new.count < old.count { new.append(0) }
        while old.count < new.count { old.append(0) }
        return old.lexicographicallyPrecedes(new)
    }

    /// The first sentence of the first three list items above the install steps.
    static func notes(_ body: String) -> [String] {
        var found: [String] = []
        for line in body.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("#") {
                let title = line.drop { $0 == "#" || $0 == " " }.lowercased()
                if title.hasPrefix("install") || title.hasPrefix("good to know") { break }
            }
            guard line.hasPrefix("- ") || line.hasPrefix("* ") else { continue }
            var text = String(line.dropFirst(2))
                .replacing(/\[([^\]]*)\]\([^)]*\)/) { String($0.output.1) }
                .replacing("**", with: "").replacing("`", with: "").trimmingCharacters(in: .whitespaces)
            if let end = text.range(of: ". ") { text = String(text[..<end.lowerBound]) }
            if text.hasSuffix(".") { text.removeLast() }
            if !text.isEmpty { found.append(text) }
            if found.count == 3 { break }
        }
        return found
    }
}

/// The parts of an update that touch the outside world. Tests and sample data replace them.
struct UpdateLink: Sendable {
    var fetch: @Sendable () async throws -> Release
    /// Says how far it is while it downloads
    var download: @Sendable (Release, @escaping @Sendable (Downloaded) -> Void) async throws -> URL
    var open: @MainActor @Sendable (URL) -> Bool
    /// Runs the Homebrew command where the person can see it
    var run: @MainActor @Sendable () -> Bool
    /// Nil when the person has to install it by hand
    var install: UpdateInstall?

    struct Downloaded: Equatable, Sendable { let bytes: Int64, total: Int64 }

    static let github = UpdateLink(fetch: UpdateDownload.latest, download: { try await UpdateDownload.installer($0, $1) },
                                   open: { NSWorkspace.shared.open($0) }, run: { Homebrew.run() }, install: .running())
}

enum UpdateDownload {
    enum Problem: Error { case answer, damaged }

    static let folder = URL.cachesDirectory.appending(path: "local.limity/Updates")

    /// Keeps no cookies and says nothing about this Mac or the person.
    private static func session() -> URLSession {
        let setup = URLSessionConfiguration.ephemeral
        setup.httpAdditionalHeaders = ["User-Agent": "Limity", "Accept-Language": "en"]
        setup.timeoutIntervalForRequest = 20
        return URLSession(configuration: setup)
    }

    static func latest() async throws -> Release {
        let session = session()
        defer { session.finishTasksAndInvalidate() }
        let (data, answer) = try await session.data(from: Release.latest)
        guard (answer as? HTTPURLResponse)?.statusCode == 200, let release = Release(data) else { throw Problem.answer }
        return release
    }

    /// Keeps hold of the download, because only the task knows how far it is.
    private final class Watcher: NSObject, URLSessionTaskDelegate {
        let task = OSAllocatedUnfairLock<URLSessionTask?>(initialState: nil)
        func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) { self.task.withLock { $0 = task } }
    }

    static func installer(_ release: Release, in folder: URL = folder,
                          _ progress: @escaping @Sendable (UpdateLink.Downloaded) -> Void = { _ in }) async throws -> URL {
        let session = session()
        defer { session.finishTasksAndInvalidate() }
        let watcher = Watcher()
        let watching = Task {
            while !Task.isCancelled {
                try await Task.sleep(for: .milliseconds(200))
                guard let task = watcher.task.withLock({ $0 }), task.countOfBytesExpectedToReceive > 0 else { continue }
                progress(.init(bytes: task.countOfBytesReceived, total: task.countOfBytesExpectedToReceive))
            }
        }
        defer { watching.cancel() }
        let (file, answer) = try await session.download(from: release.installer, delegate: watcher)
        defer { try? FileManager.default.removeItem(at: file) }
        guard (answer as? HTTPURLResponse)?.statusCode == 200 else { throw Problem.answer }
        return try keep(file, release, in: folder)
    }

    /// Checks the file is the one that was published before it goes anywhere it can be opened.
    static func keep(_ file: URL, _ release: Release, in folder: URL) throws -> URL {
        let sum = SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
        guard sum == release.sha256.lowercased() else { throw Problem.damaged }
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var kept = folder.appending(path: "Limity-\(release.version).dmg")
        try FileManager.default.moveItem(at: file, to: kept)
        // The same mark a browser leaves, so macOS still does its own check of the new version.
        var values = URLResourceValues()
        values.quarantineProperties = [kLSQuarantineTypeKey as String: kLSQuarantineTypeOtherDownload as String,
                                       kLSQuarantineAgentNameKey as String: "Limity"]
        try kept.setResourceValues(values)
        return kept
    }
}

enum Homebrew {
    static let command = "brew update && brew upgrade limity"

    /// Homebrew keeps the app in its Cellar, and the one in Applications is a link to it.
    static func owns(_ app: URL) -> Bool { app.resolvingSymlinksInPath().path.contains("/Cellar/limity/") }

    static let script = """
    #!/bin/bash
    export PATH="$PATH:/opt/homebrew/bin:/usr/local/bin"
    echo "\(command)"
    if \(command); then
        echo
        echo "Done. Quit Limity and open it again to use the new version."
    fi

    """

    /// A file Terminal opens and runs. Unlike controlling Terminal, that needs no permission.
    @MainActor static func run() -> Bool {
        let file = UpdateDownload.folder.appending(path: "Update Limity.command")
        do {
            try FileManager.default.createDirectory(at: UpdateDownload.folder, withIntermediateDirectories: true)
            try Data(script.utf8).write(to: file)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        } catch { return false }
        return NSWorkspace.shared.open(file)
    }
}

/// Looks for a newer version and takes the person through installing it.
@MainActor @Observable final class Updates {
    enum Step: Equatable { case offer, downloading, failed, finish(URL), ready(URL) }

    /// The version running now. Nil when it isn't running as an app, so nothing is checked.
    let current: String?
    /// Which test build of that version this is. Nil for a release.
    let test: Int?
    let homebrew: Bool
    @ObservationIgnored private let prefs: Prefs
    @ObservationIgnored private let link: UpdateLink
    private(set) var checking = false
    /// The last check didn't work
    private(set) var failed = false
    /// Set only while it is newer than this one
    private(set) var release: Release?
    private(set) var step = Step.offer
    private(set) var downloaded: UpdateLink.Downloaded?
    /// Why the last try failed, when that was the connection
    private(set) var offline = false
    @ObservationIgnored private var work: Task<Void, Never>?
    /// Downloads and installs by itself, and only asks for a restart
    var installs: Bool { link.install != nil && !homebrew }
    /// Shows the pop-up. True when the person asked for it.
    @ObservationIgnored var present: (Bool) -> Void = { _ in }

    static var running: String? { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String }

    static var testBuild: Int? { Bundle.main.infoDictionary?["LimityTestBuild"] as? Int }

    /// "3.0", or "3.0, test build 4"
    var label: String? { current.map { version in test.map { "\(version), test build \($0)" } ?? version } }

    /// The released 3.0 is newer than every test build of 3.0.
    private func isNewer(_ version: String, than current: String) -> Bool {
        Release.isNewer(version, than: current) || (test != nil && Release.numbers(version) != nil && !Release.isNewer(current, than: version))
    }

    init(_ prefs: Prefs, current: String? = Updates.running, test: Int? = Updates.testBuild, homebrew: Bool = Homebrew.owns(Bundle.main.bundleURL), link: UpdateLink = .github) {
        self.prefs = prefs; self.current = current; self.test = test; self.homebrew = homebrew; self.link = link
    }

    /// When the app opens, and then once a day. After a failed check, the next hour tries again.
    func checkIfDue(opening: Bool = false, now: Date = Date()) async {
        guard prefs.checkUpdates else { return }
        if !opening, !failed, let last = prefs.updateChecked, (0..<86_400).contains(now.timeIntervalSince(last)) { return }
        await check(now: now)
        guard prefs.checkUpdates, let release, !failed, prefs.updateSeen != release.version else { return }
        present(false)
    }

    func check(now: Date = Date()) async {
        guard let current, !checking else { return }
        checking = true
        defer { checking = false }
        do {
            let found = try await link.fetch()
            failed = false
            prefs.updateChecked = now
            guard isNewer(found.version, than: current) else { release = nil; startOver(); return }
            // An installer that is already on its way belongs to the version on screen.
            if step == .downloading { return }
            if found.version != release?.version { startOver() }
            release = found
        } catch { failed = true }
    }

    /// The pop-up is on screen, so it doesn't open by itself again for this version.
    func shown() { if let release { prefs.updateSeen = release.version } }

    func update() async {
        guard let release, step != .downloading else { return }
        step = .downloading
        downloaded = nil
        offline = false
        let task = Task { await download(release) }
        work = task
        await task.value
    }

    private func download(_ release: Release) async {
        do {
            let file = try await link.download(release) { [weak self] now in
                Task { @MainActor in if let self, self.step == .downloading { self.downloaded = now } }
            }
            try Task.checkCancellation()
            if installs, let install = link.install {
                let staged = try await install.stage(file, release)
                guard !Task.isCancelled else { return Self.clear(staged) }
                step = .ready(staged)
            } else { step = link.open(file) ? .finish(file) : .failed }
        } catch {
            guard !Task.isCancelled else { return }
            offline = error is URLError
            step = .failed
        }
    }

    func cancel() {
        guard step == .downloading else { return }
        work?.cancel()
        step = .offer
    }

    private func startOver() {
        if case .ready(let staged) = step { Self.clear(staged) }
        step = .offer
    }

    /// A prepared version sits alone in a folder made for it.
    private static func clear(_ staged: URL) { try? FileManager.default.removeItem(at: staged.deletingLastPathComponent()) }

    /// Puts the new version in place and asks to be opened again. The app should close when this is true.
    func restart() -> Bool {
        guard putInPlace() else { return false }
        link.install?.reopen()
        return true
    }

    /// "Later" means the next time the app closes.
    func closing() { _ = putInPlace() }

    private func putInPlace() -> Bool {
        guard case .ready(let staged) = step, let install = link.install else { return false }
        do {
            try install.replace(staged)
            step = .offer
            return true
        } catch {
            offline = false
            startOver()
            step = .failed
            return false
        }
    }

    /// The installer may have been cleared away since. Then it is downloaded again.
    func showInstaller() { if case .finish(let file) = step, !link.open(file) { step = .offer } }

    /// Returns whether Terminal opened.
    func runHomebrew() -> Bool { link.run() }

    /// What the version row in Settings says.
    func status(_ now: Date, clock: WallClock = WallClock()) -> (text: String, button: String) {
        if checking { return ("Checking for updates", "Check now") }
        if let release, case .ready = step { return ("Version \(release.version) is ready", "See update") }
        if let release { return ("Version \(release.version) is available", "See update") }
        if failed { return ("Couldn’t check for updates. You may be offline", "Try again") }
        guard let last = prefs.updateChecked else { return ("Not checked yet", "Check now") }
        return ("Up to date, checked \(clock.day(last, now: now)) at \(clock.time(last))", "Check now")
    }

    /// Sample data. Nothing is fetched, downloaded or opened.
    static func demo(_ prefs: Prefs, homebrew: Bool = false, installs: Bool = false) -> Updates {
        let sample = Release(version: "2.2", notes: ["Limity tells you when there’s a new version", "Claude connects when you only have the Claude app",
                                                     "The sign-in page opens when Claude Code is signed out"],
                             page: URL(string: Release.project + "releases")!, installer: URL(string: Release.project)!, sha256: "")
        let link = UpdateLink(fetch: { sample }, download: { _, progress in
            for part in 1...(installs ? 31 : 1) {
                try await Task.sleep(for: .seconds(installs ? 0.1 : 1))
                progress(.init(bytes: Int64(part) * 1_000_000, total: 31_000_000))
            }
            return URL(filePath: "/")
        }, open: { _ in true }, run: { true },
           install: installs ? UpdateInstall(stage: { _, _ in URL(filePath: "/limity-sample/new/Limity.app") }, replace: { _ in }, reopen: {}) : nil)
        return Updates(prefs, current: "2.1.1", homebrew: homebrew, link: link)
    }
}
