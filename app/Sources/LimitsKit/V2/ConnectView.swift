import AppKit
import SwiftUI

/// First launch, and the plus button.
struct ConnectView: View {
    @Bindable var dashboard: Dashboard
    var done: () -> Void = {}
    private let shell: ShellModel
    @State private var all: Bool
    @State private var adding = false

    private static let common: [Service] = [.claude, .codex, .gemini, .muse]

    init(dashboard: Dashboard, shell: ShellModel? = nil, showAll: Bool = false, done: @escaping () -> Void = {}) {
        self.dashboard = dashboard
        self.done = done
        self.shell = shell ?? ShellModel(dashboard)
        _all = State(initialValue: showAll)
    }

    private var listed: [Service] { all ? Self.common + Service.allCases.filter { !Self.common.contains($0) } : Self.common }

    var body: some View {
        if adding {
            AddToolView(dashboard: dashboard, done: { adding = false }, cancel: { adding = false })
        } else { list }
    }

    private var ready: Bool { !shell.connections.services.isEmpty || !dashboard.prefs.byHand.isEmpty }

    @ViewBuilder private var list: some View {
        let suggested = listed.first { !shell.connections.contains($0) }
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                AppIconArt(size: 64, background: dashboard.prefs.catColor.color).accessibilityHidden(true).padding(.bottom, 16)
                Text("See what’s left on every AI tool").font(Theme.title).foregroundStyle(Theme.primary)
                    .frame(height: 32).accessibilityAddTraits(.isHeader)
                Text("Sign in to one tool to start. You can add more later").font(Theme.body)
                    .foregroundStyle(Theme.secondary).padding(.top, 4)
            }.padding(EdgeInsets(top: 52, leading: 24, bottom: 20, trailing: 24))
            ForEach(listed, id: \.self) { service in
                Hairline()
                ConnectRow(service: service, shell: shell, strong: service == suggested && !ready)
            }
            Hairline()
            other
            Hairline()
            HStack(spacing: 16) {
                Text(shell.connections.services.isEmpty ? "Nothing is checked until you choose a tool" : "Only connected tools are checked").font(Theme.meta).foregroundStyle(Theme.muted)
                Spacer()
                if !all {
                    Button("Show all tools") { all = true }.buttonStyle(.plain)
                        .font(Theme.metaMedium).foregroundStyle(Theme.primary)
                }
                if ready {
                    Button("Done", action: done).buttonStyle(ShellButton(strong: true)).keyboardShortcut(.defaultAction)
                }
            }.padding(.horizontal, 24).frame(height: 48)
        }
        .frame(width: 520).fixedSize(horizontal: false, vertical: true).background(Theme.window)
    }

    private var other: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                WindowIcon(kind: .plus).foregroundStyle(Theme.secondary).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text("My tool isn’t here").font(Theme.bodyMedium).foregroundStyle(Theme.primary)
                    Text(dashboard.prefs.byHand.isEmpty ? "Add any AI tool yourself" : "You added " + Words.list(dashboard.prefs.byHand.map(\.name)))
                        .font(Theme.meta).foregroundStyle(Theme.secondary)
                }.lineLimit(1)
            }.accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button("Add") { adding = true }.buttonStyle(ShellButton()).accessibilityLabel("Add a tool yourself")
        }.padding(.horizontal, 24).frame(height: 56)
    }
}

private struct ConnectRow: View {
    let service: Service
    let shell: ShellModel
    let strong: Bool

    private var phase: Connector.Phase? { shell.connector.phase(service) }
    private var connected: Bool { shell.connections.contains(service) }

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                ToolMark(service: service, size: 20).foregroundStyle(Theme.primary).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(service.short).font(Theme.bodyMedium).foregroundStyle(Theme.primary)
                    Text(caption).font(Theme.meta).foregroundStyle(Theme.secondary)
                }.lineLimit(1)
            }.accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            controls
        }.padding(.horizontal, 24).frame(height: 56)
    }

    private var caption: String {
        switch phase {
        case .checking: "Checking usage"
        case .browser: "Waiting for your browser"
        case .window: "Finish in the sign-in window"
        case .missing: "Not installed on this Mac"
        case .note(let text): text
        case nil: connected ? "Checked every 10 minutes" : service.routeText
        }
    }

    @ViewBuilder private var controls: some View {
        switch phase {
        case .checking, .browser:
            ProgressView().controlSize(.small).accessibilityHidden(true)
            Button("Cancel") { shell.connector.cancel(service) }.buttonStyle(ShellButton())
                .accessibilityLabel("Cancel \(service.short)")
        case .window:
            Button("Show window") { shell.dashboard.store.signIn(service) }.buttonStyle(ShellButton())
                .accessibilityLabel("Show the \(service.short) sign-in window")
        case .missing:
            if let link = service.download {
                Link("Get it", destination: link).font(Theme.bodyMedium).foregroundStyle(Theme.primary)
                    .accessibilityLabel("Get \(service.short)")
            }
            connect("Try again")
        case .note: connect("Try again")
        case nil:
            if connected {
                Button("Disconnect") { shell.connector.disconnect(service) }.buttonStyle(.plain)
                    .font(Theme.meta).foregroundStyle(Theme.muted).accessibilityLabel("Disconnect \(service.short)")
                Label("Connected", systemImage: "checkmark").font(Theme.bodyMedium).foregroundStyle(Theme.secondary)
                    .accessibilityLabel("\(service.short) is connected")
            } else { connect(service.route == .window ? "Connect" : service.route == .check ? "Check" : "Sign in") }
        }
    }

    private func connect(_ title: String) -> some View {
        Button(title) { shell.connector.connect(service) }.buttonStyle(ShellButton(strong: strong))
            .accessibilityLabel("\(title), \(service.short)")
    }
}
