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
    /// Service raw values the person hid
    var hidden: Set<String> { didSet { defaults.set(Array(hidden).sorted(), forKey: "hidden") } }
    /// Tools the person fills in themselves
    var byHand: [HandTool] { didSet { defaults.set(try? JSONEncoder().encode(byHand), forKey: "byHand") } }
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
    /// Anonymous usage statistics. Nothing is sent until `toldAboutUsage` is true as well
    var shareUsage: Bool { didSet { defaults.set(shareUsage, forKey: "shareUsage") } }
    /// The person has read that usage is shared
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
        mode = defaults.string(forKey: "mode").flatMap(MenuBarMode.init) ?? .average
        chosen = defaults.string(forKey: "chosen") ?? ""
        showCat = flag("showCat", true); showPercent = flag("showPercent", true); catMoves = flag("catMoves", true)
        sort = defaults.string(forKey: "sort").flatMap(SortOrder.init) ?? .least
        order = defaults.stringArray(forKey: "order") ?? []
        hidden = Set(defaults.stringArray(forKey: "hidden") ?? [])
        byHand = HandTool.decode(defaults.data(forKey: "byHand"))
        alertLow = flag("alertLow", true); alertBack = flag("alertBack", true)
        alertBank = flag("alertBank", true); alertSignOut = flag("alertSignOut", true)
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
