import Foundation
import Observation

enum MenuBarMode: String, CaseIterable { case average, lowest, one }
enum LimitFilter: String, CaseIterable { case all = "All", hourly = "Hourly", daily = "Daily", weekly = "Weekly" }
enum SortOrder: String, CaseIterable {
    case least = "Least left", soonest = "Runs out first", reset = "Resets first", name = "Name", mine = "My order"
}

/// Everything the person chose. Saved as soon as it changes.
@MainActor @Observable final class Prefs {
    @ObservationIgnored private let defaults: UserDefaults
    var mode: MenuBarMode { didSet { defaults.set(mode.rawValue, forKey: "mode") } }
    /// ToolRow id used when mode is .one
    var chosen: String { didSet { defaults.set(chosen, forKey: "chosen") } }
    var showCat: Bool { didSet { defaults.set(showCat, forKey: "showCat") } }
    var showPercent: Bool { didSet { defaults.set(showPercent, forKey: "showPercent") } }
    var catMoves: Bool { didSet { defaults.set(catMoves, forKey: "catMoves") } }
    var sort: SortOrder { didSet { defaults.set(sort.rawValue, forKey: "sort") } }
    /// ToolRow ids, first to last
    var order: [String] { didSet { defaults.set(order, forKey: "order") } }
    /// What the person called an account, such as "Work", by Account raw value
    var accountNames: [String: String] { didSet { defaults.set(try? JSONEncoder().encode(accountNames), forKey: "accountNames") } }
    /// Account raw values the person hid
    var hidden: Set<String> { didSet { defaults.set(Array(hidden).sorted(), forKey: "hidden") } }
    /// Tools the person fills in themselves
    var byHand: [HandTool] { didSet { defaults.set(try? JSONEncoder().encode(byHand), forKey: "byHand") } }
    /// Off, no alert of any kind is shown. The choices below stay as they are.
    var alerts: Bool { didSet { defaults.set(alerts, forKey: "alertsOn") } }
    /// The person has answered the question about alerts in the main window
    var alertsOffered: Bool { didSet { defaults.set(alertsOffered, forKey: "alertsOffered") } }
    /// How much is left when "low" begins. Only for alerts: orange always means 20%.
    var alertLevel: Double { didSet { defaults.set(alertLevel, forKey: "alertLevel") } }
    static let levels = [0.1, 0.2, 0.3, 0.5]
    var alertEarly: Bool { didSet { defaults.set(alertEarly, forKey: "alertEarly") } }
    var alertModel: Bool { didSet { defaults.set(alertModel, forKey: "alertModel") } }
    /// Opens and closes the pop-up from any app. Nil until the person sets one.
    var shortcut: Shortcut? { didSet { defaults.set(try? JSONEncoder().encode(shortcut), forKey: "shortcut") } }
    var alertLow: Bool { didSet { defaults.set(alertLow, forKey: "alertLow") } }
    var alertBack: Bool { didSet { defaults.set(alertBack, forKey: "alertBack") } }
    var alertBank: Bool { didSet { defaults.set(alertBank, forKey: "alertBank") } }
    var alertSignOut: Bool { didSet { defaults.set(alertSignOut, forKey: "alertSignOut") } }
    /// Look for a new version when the app opens and once a day
    var checkUpdates: Bool { didSet { defaults.set(checkUpdates, forKey: "checkUpdates") } }
    /// The last time a check worked
    var updateChecked: Date? { didSet { defaults.set(updateChecked, forKey: "updateChecked") } }
    /// The newest version the pop-up was shown for
    var updateSeen: String? { didSet { defaults.set(updateSeen, forKey: "updateSeen") } }
    /// Anonymous usage statistics. The switch is in Settings
    var shareUsage: Bool { didSet { defaults.set(shareUsage, forKey: "shareUsage") } }
    /// "Get started" was clicked, right above the line that says usage is shared
    var toldAboutUsage: Bool { didSet { defaults.set(toldAboutUsage, forKey: "toldAboutUsage") } }
    /// The version and the day last counted
    @ObservationIgnored var usageVersion: String? { didSet { defaults.set(usageVersion, forKey: "usageVersion") } }
    @ObservationIgnored var usageDay: Date? { didSet { defaults.set(usageDay, forKey: "usageDay") } }
    /// A random number that stands for this copy of the app. Made the first time it is needed
    var usageID: String {
        if let id = defaults.string(forKey: "usageID") { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: "usageID")
        return id
    }
    /// While a window is open
    var showInDock: Bool { didSet { defaults.set(showInDock, forKey: "showInDock") } }
    /// Behind the cat in alerts and in the Dock
    var catColor: CatColor { didSet { defaults.set(catColor.rawValue, forKey: "catColor") } }
    var look: Look { didSet { defaults.set(look.rawValue, forKey: "look") } }
    /// The main window has said what the app does
    var introduced: Bool { didSet { defaults.set(introduced, forKey: "introduced") } }
    var welcomed: Bool { didSet { defaults.set(welcomed, forKey: "welcomed") } }

    init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func flag(_ key: String, _ fallback: Bool) -> Bool { defaults.object(forKey: key) as? Bool ?? fallback }
        mode = defaults.string(forKey: "mode").flatMap(MenuBarMode.init) ?? .lowest
        chosen = defaults.string(forKey: "chosen") ?? ""
        showCat = flag("showCat", true); showPercent = flag("showPercent", true); catMoves = flag("catMoves", true)
        sort = defaults.string(forKey: "sort").flatMap(SortOrder.init) ?? .least
        order = defaults.stringArray(forKey: "order") ?? []
        hidden = Set(defaults.stringArray(forKey: "hidden") ?? [])
        accountNames = defaults.data(forKey: "accountNames").flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        byHand = HandTool.decode(defaults.data(forKey: "byHand"))
        alertLow = flag("alertLow", true); alertBack = flag("alertBack", true)
        alertBank = flag("alertBank", true); alertSignOut = flag("alertSignOut", true)
        alerts = flag("alertsOn", true); alertsOffered = flag("alertsOffered", false)
        alertEarly = flag("alertEarly", true); alertModel = flag("alertModel", true)
        let level = defaults.object(forKey: "alertLevel") as? Double ?? 0.2
        alertLevel = Self.levels.contains(level) ? level : 0.2
        shortcut = defaults.data(forKey: "shortcut").flatMap { try? JSONDecoder().decode(Shortcut.self, from: $0) }
        checkUpdates = flag("checkUpdates", true)
        updateChecked = defaults.object(forKey: "updateChecked") as? Date
        updateSeen = defaults.string(forKey: "updateSeen")
        shareUsage = flag("shareUsage", true); toldAboutUsage = flag("toldAboutUsage", false)
        usageVersion = defaults.string(forKey: "usageVersion")
        usageDay = defaults.object(forKey: "usageDay") as? Date
        showInDock = flag("showInDock", true)
        catColor = defaults.string(forKey: "catColor").flatMap(CatColor.init) ?? .orange
        look = defaults.string(forKey: "look").flatMap(Look.init) ?? .mac
        welcomed = flag("welcomed", false); introduced = flag("introduced", false)
    }

    /// Throwaway preferences for demos and tests.
    static func scratch() -> Prefs {
        let name = "limits2.scratch." + UUID().uuidString
        let store = UserDefaults(suiteName: name)!
        store.removePersistentDomain(forName: name)
        return Prefs(store)
    }
}
