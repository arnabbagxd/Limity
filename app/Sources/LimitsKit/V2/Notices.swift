import AppKit
import Observation
import UserNotifications

/// What macOS says about notifications from this app
enum NoticeAccess: Equatable {
    /// Not looked up yet
    case unknown
    case notAsked, allowed, denied
    /// macOS can't show them for this copy of the app, so it shows its own alerts
    case unavailable
}

/// The parts of macOS notifications that are used, so tests need no real ones.
@MainActor protocol NoticeCenter: AnyObject {
    func status() async -> UNAuthorizationStatus
    func request() async throws -> Bool
    func add(_ notice: Notice) async throws
}

/// One notification
struct Notice: Equatable {
    let id: String, title: String, text: String
    /// Where a click leads
    let target: String
    /// The tool the button opens
    let instead: Service?
}

@MainActor @Observable final class Notices {
    private(set) var access = NoticeAccess.unknown
    /// macOS's question is on the screen
    private(set) var asking = false
    @ObservationIgnored private let center: NoticeCenter?
    /// Shows the app's own alerts
    @ObservationIgnored var fallback: ([AlertEvent]) -> Void = { _ in }
    @ObservationIgnored private var refused = false

    /// Without a center, macOS is never asked.
    init(_ center: NoticeCenter? = nil) {
        self.center = center
        if center == nil { access = .unavailable }
    }

    /// macOS refuses apps that run from a disk image or a temporary folder, and a "no" given there would last.
    static func installed(_ bundle: URL = Bundle.main.bundleURL, home: URL = .homeDirectory) -> Bool {
        let path = bundle.standardizedFileURL.path
        return path.hasSuffix(".app") && ["/Applications/", home.path + "/Applications/"].contains { path.hasPrefix($0) }
    }

    /// People change this in System Settings, so it is read again whenever it matters.
    func read() async {
        guard let center else { return }
        switch await center.status() {
        case .notDetermined: access = refused ? .unavailable : .notAsked
        case .denied: access = .denied
        default: access = .allowed
        }
    }

    /// Shows macOS's question, once.
    func ask() async {
        guard let center, !asking else { return }
        asking = true
        defer { asking = false }
        do { _ = try await center.request() } catch {
            // A "no" is an error too, and then the status says so. Without an answer, macOS refused to ask.
            refused = true
        }
        await read()
    }

    func show(_ events: [AlertEvent], target: ([AlertEvent]) -> Screen) async {
        guard !events.isEmpty else { return }
        await read()
        switch access {
        case .allowed:
            for group in Self.groups(events) {
                let notice = Self.notice(group, target(group))
                do { try await center?.add(notice) } catch { fallback(group) }
            }
        case .unavailable: fallback(events)
        case .unknown, .notAsked, .denied: break
        }
    }

    /// The last one covers the rest, so many changes at once never fill the screen.
    static func groups(_ events: [AlertEvent]) -> [[AlertEvent]] {
        let most = AlertDeck.most
        guard events.count > most else { return events.map { [$0] } }
        return events.prefix(most - 1).map { [$0] } + [Array(events.dropFirst(most - 1))]
    }

    static func notice(_ events: [AlertEvent], _ screen: Screen) -> Notice {
        let words = AlertEvent.summary(events)
        // A newer alert of the same kind about the same tool replaces the old one.
        let id = events.count == 1 ? "\(events[0].hand ?? events[0].tool)|\(events[0].kind)" : "several"
        var target = ""
        if case .tool(let tool) = screen { target = tool }
        return Notice(id: id, title: words.title, text: words.text, target: target, instead: events.count == 1 ? events[0].instead : nil)
    }

    static func openSettings() {
        let id = Bundle.main.bundleIdentifier ?? ""
        guard let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=" + id) else { return }
        NSWorkspace.shared.open(url)
    }
}

/// The real one. Only made for the installed app: macOS stops a program that has no bundle and asks for this.
@MainActor final class MacNotices: NSObject, NoticeCenter, UNUserNotificationCenterDelegate {
    private let center = UNUserNotificationCenter.current()
    /// A click. An empty text means the overview.
    var opened: (String) -> Void = { _ in }
    private static let open = "open", target = "target"

    override init() {
        super.init()
        center.delegate = self
        center.setNotificationCategories(Set(Service.allCases.map { service in
            let button = UNNotificationAction(identifier: Self.open, title: "Open " + service.short)
            return UNNotificationCategory(identifier: service.rawValue, actions: [button], intentIdentifiers: [])
        }))
    }

    func status() async -> UNAuthorizationStatus { await center.notificationSettings().authorizationStatus }
    func request() async throws -> Bool { try await center.requestAuthorization(options: [.alert]) }

    func add(_ notice: Notice) async throws {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.text
        content.userInfo = [Self.target: notice.target]
        if let instead = notice.instead { content.categoryIdentifier = instead.rawValue }
        try await center.add(UNNotificationRequest(identifier: notice.id, content: content, trigger: nil))
    }

    // Also shown while one of the app's windows is in front
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list] }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let content = response.notification.request.content
        let action = response.actionIdentifier, category = content.categoryIdentifier
        let target = content.userInfo["target"] as? String ?? ""
        await MainActor.run {
            if action == Self.open { Service(rawValue: category)?.open() }
            else if action == UNNotificationDefaultActionIdentifier { opened(target) }
        }
    }
}

extension Service {
    /// The tool's own app, best first
    private var apps: [String] {
        switch self {
        case .claude: ["com.anthropic.claudefordesktop"]
        case .codex: ["com.openai.codex", "com.openai.chat"]
        case .antigravity: ["com.google.antigravity"]
        default: []
        }
    }

    /// Where to use the tool, not where its limits are shown
    var home: URL {
        let page = switch self {
        case .claude, .duet: "https://claude.ai/"
        case .codex: "https://chatgpt.com/"
        case .antigravity: "https://antigravity.google/"
        case .gemini: "https://gemini.google.com/app"
        case .muse: "https://muse.ai/"
        case .grok: "https://cursor.com/"
        case .copilot: "https://github.com/copilot"
        }
        return URL(string: page)!
    }

    /// Opens the tool's app if it is on this Mac, or else its website.
    @MainActor func open() {
        let workspace = NSWorkspace.shared
        if let app = apps.lazy.compactMap({ workspace.urlForApplication(withBundleIdentifier: $0) }).first {
            workspace.openApplication(at: app, configuration: .init())
        } else { workspace.open(home) }
    }
}
