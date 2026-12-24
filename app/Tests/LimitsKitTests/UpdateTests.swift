import AppKit
import SwiftUI
import Testing
@testable import LimitsKit

private func answer(_ tag: String = "v2.2", asset: String = "Limity-2.2.dmg", digest: String? = "sha256:" + String(repeating: "a", count: 64),
                    host: String = "https://github.com/arnabbagxd/Limity/releases/download/v2.2/", body: String = "") throws -> Data {
    var file: [String: Any] = ["name": asset, "browser_download_url": host + asset]
    file["digest"] = digest
    return try JSONSerialization.data(withJSONObject: ["tag_name": tag, "body": body, "assets": [file]])
}

private func release(_ version: String) -> Release {
    Release(version: version, notes: ["One"], page: URL(string: Release.project)!, installer: URL(string: Release.project)!, sha256: "")
}

/// A made-up GitHub that counts what it is asked.
@MainActor private final class Hub {
    var latest: String? = "2.2"
    var broken = false, opens = true
    var checks = 0, downloads = 0, opened = 0, shown: [Bool] = []
    let prefs = Prefs.scratch()

    func updates(_ current: String? = "2.1.1") -> Updates {
        let link = UpdateLink(fetch: { try await self.fetch() }, download: { _ in try await self.download() },
                              open: { _ in self.opened += 1; return self.opens }, run: { true })
        let updates = Updates(prefs, current: current, homebrew: false, link: link)
        updates.present = { [weak updates] in self.shown.append($0); updates?.shown() }
        return updates
    }
    private func fetch() throws -> Release {
        checks += 1
        guard let latest else { throw URLError(.notConnectedToInternet) }
        return release(latest)
    }
    private func download() throws -> URL {
        downloads += 1
        if broken { throw URLError(.networkConnectionLost) }
        return URL(filePath: "/installer.dmg")
    }
}

@Suite(.serialized) @MainActor struct UpdateTests {
    @Test func versionsCompareAsNumbers() {
        #expect(Release.isNewer("2.10", than: "2.9"))
        #expect(Release.isNewer("2.1.1", than: "2.1"))
        #expect(Release.isNewer("3", than: "2.9.9"))
        #expect(!Release.isNewer("2.1", than: "2.1.0"))
        #expect(!Release.isNewer("2.1", than: "2.1.1"))
        for bad in ["", "2.", "2.2-beta", "../2", "2.2 ", "1.2.3.4.5"] { #expect(!Release.isNewer(bad, than: "1.0")) }
    }

    @Test func readsGitHubsAnswer() throws {
        let found = try #require(Release(answer(body: "- New")))
        #expect(found.version == "2.2" && found.notes == ["New"])
        #expect(found.page.absoluteString == "https://github.com/arnabbagxd/Limity/releases/tag/v2.2")
        #expect(found.installer.lastPathComponent == "Limity-2.2.dmg")
    }

    @Test func refusesAnythingThatCannotBeChecked() throws {
        #expect(try Release(answer(digest: nil)) == nil)
        #expect(try Release(answer(digest: "sha256:12")) == nil)
        #expect(try Release(answer(host: "https://example.com/")) == nil)
        #expect(try Release(answer(asset: "Other.dmg")) == nil)
        #expect(try Release(answer("v2.2-beta")) == nil)
        #expect(Release(Data("<html>".utf8)) == nil)
    }

    @Test func notesAreShort() {
        let body = """
        Intro.

        ## Fixed

        - If you have the Claude app, **Limity** uses `it`. Before, it didn't.
        - See [the guide](https://example.com) now.
        1. Not this

        ## Install

        - Not this either
        """
        #expect(Release.notes(body) == ["If you have the Claude app, Limity uses it", "See the guide now"])
        #expect(Release.notes("- a\r\n- b\r\n- c\r\n- d") == ["a", "b", "c"])
        #expect(Release.notes("").isEmpty)
    }

    @Test func opensOnceForEachVersion() async {
        let hub = Hub()
        await hub.updates().checkIfDue(opening: true)
        #expect(hub.shown == [false])
        let again = hub.updates()
        await again.checkIfDue(opening: true)
        #expect(hub.shown == [false] && again.release?.version == "2.2", "Later lasts until the next version, and Settings still has it")
        hub.latest = "2.3"
        await hub.updates().checkIfDue(opening: true)
        #expect(hub.shown == [false, false])
    }

    @Test func checksOnceADay() async {
        let hub = Hub(), now = Date()
        hub.latest = "2.1.1"
        let updates = hub.updates()
        await updates.checkIfDue(opening: true, now: now)
        await updates.checkIfDue(now: now + 3600)
        #expect(hub.checks == 1 && hub.shown.isEmpty && updates.release == nil)
        await updates.checkIfDue(now: now + 86_400)
        #expect(hub.checks == 2)
        hub.latest = nil
        await updates.checkIfDue(now: now + 2 * 86_400)
        await updates.checkIfDue(now: now + 2 * 86_400 + 3600)
        #expect(hub.checks == 4, "A failed check is tried again")
        await updates.checkIfDue(now: now - 86_400)
        #expect(hub.checks == 5, "A clock set back doesn't stop checks")
    }

    @Test func staysQuietWhenOff() async {
        let hub = Hub()
        hub.prefs.checkUpdates = false
        let updates = hub.updates()
        await updates.checkIfDue(opening: true)
        #expect(hub.checks == 0)
        await updates.check()
        #expect(hub.checks == 1 && hub.shown.isEmpty && updates.release != nil, "Check now still works")
        await hub.updates(nil).check()
        #expect(hub.checks == 1, "Nothing to compare outside the app")
    }

    @Test func settingsSaysWhatHappened() async {
        let hub = Hub(), now = Date(timeIntervalSince1970: 1_800_000_000)
        let updates = hub.updates(), clock = WallClock(zone: .gmt, twentyFour: false)
        #expect(updates.status(now, clock: clock) == ("Not checked yet", "Check now"))
        hub.latest = "2.1.1"
        await updates.check(now: now)
        #expect(updates.status(now, clock: clock) == ("Up to date, checked today at 8 AM", "Check now"))
        hub.latest = nil
        await updates.check(now: now)
        #expect(updates.status(now, clock: clock).button == "Try again")
        hub.latest = "2.2"
        await updates.check(now: now)
        #expect(updates.status(now, clock: clock) == ("Version 2.2 is available", "See update"))
    }

    @Test func updatesInSteps() async {
        let hub = Hub(), updates = hub.updates()
        await updates.check()
        hub.broken = true
        await updates.update()
        #expect(updates.step == .failed && hub.opened == 0)
        hub.broken = false
        await updates.update()
        #expect(updates.step == .finish(URL(filePath: "/installer.dmg")) && hub.opened == 1)
        await updates.check()
        #expect(updates.step != .offer, "Another check doesn't lose the place")
        updates.showInstaller()
        #expect(hub.opened == 2)
        hub.opens = false
        updates.showInstaller()
        #expect(updates.step == .offer, "The installer is gone, so it can be downloaded again")
    }

    @Test func keepsOnlyThePublishedInstaller() throws {
        let place = FileManager.default.temporaryDirectory.appending(path: "updates-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: place, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: place) }
        let file = place.appending(path: "download"), folder = place.appending(path: "kept")
        try Data("abc".utf8).write(to: file)
        var wanted = release("2.2")
        wanted.sha256 = String(repeating: "0", count: 64)
        #expect(throws: UpdateDownload.Problem.self) { try UpdateDownload.keep(file, wanted, in: folder) }
        #expect(!FileManager.default.fileExists(atPath: folder.path))
        wanted.sha256 = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        let kept = try UpdateDownload.keep(file, wanted, in: folder)
        #expect(kept.lastPathComponent == "Limity-2.2.dmg")
        #expect(try kept.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties != nil, "macOS still checks it")
    }

    @Test func knowsHomebrew() throws {
        let place = FileManager.default.temporaryDirectory.appending(path: "brew-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: place) }
        let real = place.appending(path: "Cellar/limity/2.2/Limity.app"), link = place.appending(path: "Limity.app")
        try FileManager.default.createDirectory(at: real, withIntermediateDirectories: true)
        #expect(!Homebrew.owns(link))
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)
        #expect(Homebrew.owns(link) && Homebrew.owns(real))
        #expect(Homebrew.script.contains("\nif brew update && brew upgrade limity; then\n"))
    }

    @Test func windowFitsEachStep() async throws {
        _ = NSApplication.shared
        let prefs = Prefs.scratch(), updates = Updates.demo(prefs)
        let window = UpdateWindow(updates, prefs: prefs)
        window.show(asked: false)
        #expect(window.panel == nil, "Nothing to show yet")
        await updates.check()
        window.show(asked: false)
        let panel = try #require(window.panel), top = panel.frame.maxY, height = panel.frame.height
        #expect(panel.isVisible && !panel.isKeyWindow && panel.frame.width == UpdateCard.width && height > 200)
        #expect(prefs.updateSeen == "2.2")
        await updates.update()
        for _ in 0..<100 where panel.frame.height == height { try await Task.sleep(for: .milliseconds(10)) }
        #expect(panel.frame.height != height && abs(panel.frame.maxY - top) < 1, "Grows downwards")
        window.close()
        #expect(window.panel == nil && !panel.isVisible)
    }

    @Test func typingElsewhereNeverPressesAButton() async throws {
        _ = NSApplication.shared
        let prefs = Prefs.scratch(), updates = Updates.demo(prefs)
        let window = UpdateWindow(updates, prefs: prefs)
        await updates.check()
        window.show(asked: false)
        let panel = try #require(window.panel)
        panel.makeKey()
        #expect(!panel.canBecomeKey && !panel.isKeyWindow)
        // "Later" is left of the 73 point wide main button.
        func click(_ x: CGFloat, _ y: CGFloat) throws {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                panel.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                               windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            }
        }
        try await Task.sleep(for: .milliseconds(100))
        try click(UpdateCard.width - 24 - 73 - 8 - 30, 38)
        for _ in 0..<100 where window.panel != nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(window.panel == nil && updates.step == .offer, "The first click works")
        window.show(asked: true)
        #expect(window.panel?.canBecomeKey == true)
        window.close()
    }

    /// Asks the real GitHub, and downloads the installer: UPDATE_LIVE=1 ./test.sh --filter UpdateTests/live
    @Test(.enabled(if: ProcessInfo.processInfo.environment["UPDATE_LIVE"] != nil)) func live() async throws {
        let found = try await UpdateDownload.latest()
        #expect(Release.isNewer(found.version, than: "2.1") && !found.notes.isEmpty)
        let file = try await UpdateDownload.installer(found)
        #expect(file.lastPathComponent == "Limity-\(found.version).dmg")
        print("LIVE", found.version, found.notes, file.path)
    }

    /// Pictures to compare with Figma: UPDATE_SHOTS=folder ./test.sh --filter UpdateTests
    @Test(.enabled(if: ProcessInfo.processInfo.environment["UPDATE_SHOTS"] != nil)) func pictures() async throws {
        let folder = URL(filePath: ProcessInfo.processInfo.environment["UPDATE_SHOTS"]!)
        func save(_ view: some View, _ name: String, dark: Bool) async throws {
            let host = NSHostingView(rootView: view.background(Theme.desktop))
            let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20000, y: -20000), size: host.fittingSize),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = host
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(150))
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            try #require(rep.representation(using: .png, properties: [:])).write(to: folder.appending(path: name + (dark ? "-dark.png" : "-light.png")))
        }
        for dark in [true, false] {
            for homebrew in [false, true] {
                let updates = Updates.demo(.scratch(), homebrew: homebrew)
                await updates.check()
                try await save(UpdateCard(updates: updates).padding(64), homebrew ? "homebrew" : "offer", dark: dark)
                if homebrew { continue }
                await updates.update()
                try await save(UpdateCard(updates: updates).padding(64), "finish", dark: dark)
            }
            let shell = ShellModel(Dashboard.demo(prefs: .scratch()))
            try await save(SettingsPage(shell: shell).frame(width: 797, height: 1101), "settings", dark: dark)
        }
    }
}
