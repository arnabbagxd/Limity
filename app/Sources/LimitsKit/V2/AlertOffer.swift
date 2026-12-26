import SwiftUI

/// Says why, before macOS asks to allow notifications, then how to answer. In the overview, until they are allowed or someone says no here.
struct AlertOffer: View {
    enum Step: Equatable {
        case ask, asking
        /// macOS saves a "no" also when its question is closed without an answer
        case off

        var title: String {
            switch self {
            case .ask: "Know before a tool runs out"
            case .asking: "Choose Allow at the top right of your screen"
            case .off: "Notifications are off for \(appName)"
            }
        }
        var detail: String {
            switch self {
            case .ask: "Your Mac will ask to allow notifications. Change this any time in Settings"
            case .asking: "Point at the message from macOS, then choose Options and Allow"
            case .off: "Allow them in System Settings to know before a tool runs out"
            }
        }
    }

    let step: Step
    let notices: Notices
    let prefs: Prefs

    /// Someone without a tool has nothing to be alerted about yet, and the other lines go first.
    @MainActor static func step(_ notices: Notices, _ dashboard: Dashboard) -> Step? {
        let prefs = dashboard.prefs
        guard prefs.toldAboutUsage, prefs.introduced, prefs.alerts, !prefs.alertsOffered,
              !(dashboard.tools.allSatisfy { !$0.counts } && prefs.byHand.isEmpty) else { return nil }
        if notices.asking { return .asking }
        switch notices.access {
        case .notAsked: return .ask
        case .denied: return .off
        case .unknown, .allowed, .unavailable: return nil
        }
    }

    /// Once allowed, turning notifications off in System Settings is a choice, so this never comes back.
    @MainActor static func settle(_ notices: Notices, _ prefs: Prefs) {
        if notices.access == .allowed, !prefs.alertsOffered { prefs.alertsOffered = true }
    }

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(step.title).font(Theme.bodyMedium).foregroundStyle(Theme.primary)
                Text(step.detail).font(Theme.meta).foregroundStyle(Theme.secondary)
            }
            .fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
            Spacer(minLength: 12)
            switch step {
            case .ask:
                notNow
                Button("Turn on alerts") {
                    Task {
                        await notices.ask()
                        Self.settle(notices, prefs)
                    }
                }.buttonStyle(ShellButton())
            case .asking: EmptyView()
            case .off:
                notNow
                Button("Open System Settings") { Notices.openSettings() }.buttonStyle(ShellButton())
            }
        }
        // As tall without buttons, so the page doesn't move
        .frame(minHeight: 36)
        .padding(.leading, 24).padding(.trailing, 20).padding(.vertical, 11)
        .background(Theme.raised)
        .overlay(alignment: .top) { Hairline() }
        .overlay(alignment: .bottom) { Hairline() }
        .onChange(of: step) { AccessibilityNotification.Announcement(step.title + ". " + step.detail).post() }
    }

    private var notNow: some View { Button("Not now") { prefs.alertsOffered = true }.buttonStyle(ShellButton()) }
}
