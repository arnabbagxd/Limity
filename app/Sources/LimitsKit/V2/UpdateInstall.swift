import Foundation
import Security

/// Puts a downloaded version in the place of the one that is running. Tests and sample data replace the parts.
struct UpdateInstall: Sendable {
    /// Takes the app out of the installer and checks it. Nothing that is in use changes yet.
    var stage: @Sendable (URL, Release) async throws -> URL
    var replace: @Sendable (URL) throws -> Void
    /// Opens the app again once this copy has closed
    var reopen: @Sendable () -> Void

    enum Problem: Error { case installer, signature, version }

    /// Nil when this copy can't replace itself, so the person installs it by hand. Only a copy signed with a paid Apple
    /// developer account can tell that a new version comes from the same people, and it has to be able to write where it is.
    static func running(_ app: URL = Bundle.main.bundleURL) -> UpdateInstall? {
        guard app.pathExtension == "app", !app.path.contains("/AppTranslocation/"), !Homebrew.owns(app),
              FileManager.default.isWritableFile(atPath: app.path),
              FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path),
              let team = Signature.team(app) else { return nil }
        let genuine: @Sendable (URL) throws -> Void = { try Signature.check($0, team: team) }
        return UpdateInstall(stage: { try await stage($0, $1, beside: app, genuine: genuine) },
                             replace: { try replace(app, with: $0, genuine: genuine) },
                             reopen: { reopen(app) })
    }

    static func stage(_ installer: URL, _ release: Release, beside app: URL, genuine: @Sendable (URL) throws -> Void) async throws -> URL {
        let files = FileManager.default
        let disk = files.temporaryDirectory.appending(path: "limity-update-" + UUID().uuidString)
        try files.createDirectory(at: disk, withIntermediateDirectories: true)
        defer { try? files.removeItem(at: disk) }
        // In tasks of their own, so cancelling halfway never leaves the disk open.
        try await Task.detached {
            _ = try await Command.run("/usr/bin/hdiutil", ["attach", installer.path, "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", disk.path],
                                      timeout: .seconds(120))
        }.value
        let result: Result<URL, Error>
        do { result = .success(try await take(from: disk, release, beside: app, genuine: genuine)) } catch { result = .failure(error) }
        await Task.detached { _ = try? await Command.run("/usr/bin/hdiutil", ["detach", disk.path, "-force"]) }.value
        return try result.get()
    }

    private static func take(from disk: URL, _ release: Release, beside app: URL, genuine: @Sendable (URL) throws -> Void) async throws -> URL {
        let files = FileManager.default, source = disk.appending(path: "Limity.app")
        var folder: ObjCBool = false
        guard files.fileExists(atPath: source.path, isDirectory: &folder), folder.boolValue else { throw Problem.installer }
        // On the same disk as the app, so the two can change places in one step.
        let place = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        do {
            let staged = place.appending(path: app.lastPathComponent)
            // The signature is checked below, so the new version doesn't carry the "downloaded" mark that makes macOS ask again.
            _ = try await Command.run("/usr/bin/ditto", ["--noqtn", source.path, staged.path], timeout: .seconds(120))
            guard version(staged) == release.version else { throw Problem.version }
            try genuine(staged)
            try Task.checkCancellation()
            return staged
        } catch {
            try? files.removeItem(at: place)
            throw error
        }
    }

    /// Checked once more, because it may have waited for days.
    static func replace(_ app: URL, with staged: URL, genuine: (URL) throws -> Void) throws {
        try genuine(staged)
        _ = try FileManager.default.replaceItemAt(app, withItemAt: staged, options: .usingNewMetadataOnly)
        try? FileManager.default.removeItem(at: staged.deletingLastPathComponent())
    }

    static func version(_ app: URL) -> String? {
        guard let data = try? Data(contentsOf: app.appending(path: "Contents/Info.plist")) else { return nil }
        let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        return list?["CFBundleShortVersionString"] as? String
    }

    /// Two copies never run at once, so this waits for the old one to close. It gives up after 30 seconds.
    static let waiting = #"for _ in $(seq 300); do kill -0 "$1" 2>/dev/null || { exec "$3" "$2"; }; sleep 0.1; done"#

    static func reopen(_ app: URL, after process: Int32 = ProcessInfo.processInfo.processIdentifier, with opener: String = "/usr/bin/open") {
        let shell = Process()
        shell.executableURL = URL(filePath: "/bin/sh")
        shell.arguments = ["-c", waiting, "sh", String(process), app.path, opener]
        try? shell.run()
    }
}

/// Who signed an app
enum Signature {
    private static let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate | kSecCSCheckNestedCode)
    /// Signed with a paid Apple developer account, for giving out outside the App Store
    private static let developer = "anchor apple generic and certificate 1[field.1.2.840.113635.100.6.2.6] exists "
        + "and certificate leaf[field.1.2.840.113635.100.6.1.13] exists and identifier \"local.limity\""

    static func check(_ app: URL, team: String? = nil) throws {
        var code: SecStaticCode?, rule: SecRequirement?
        let text = developer + (team.map { " and certificate leaf[subject.OU] = \"\($0)\"" } ?? "")
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(text as CFString, [], &rule) == errSecSuccess, let rule,
              SecStaticCodeCheckValidity(code, flags, rule) == errSecSuccess else { throw UpdateInstall.Problem.signature }
    }

    /// Nil for the free builds, which nobody can be told apart by.
    static func team(_ app: URL) -> String? {
        var code: SecStaticCode?, info: CFDictionary?
        guard (try? check(app)) != nil, SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let team = (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String,
              !team.isEmpty, team.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return team
    }
}
