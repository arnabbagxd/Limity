import AppKit
import SwiftUI

/// How to add the extension, once. Closes by itself as soon as the browser answers.
struct BrowserSetup: View {
    let connector: Connector
    @State private var folder: URL?
    @State private var failed = false

    private var browser: Browser? { Browser.known.first { $0.name == connector.browser?.name } }

    var body: some View {
        let name = connector.browser?.name ?? "your browser"
        VStack(alignment: .leading, spacing: 0) {
            Text("Add \(appName) to \(name)").font(Theme.heading).accessibilityAddTraits(.isHeader)
            Text("You do this once. \(appName) then uses the accounts you’re already signed in to, and your sign-ins stay in \(name).")
                .foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true).padding(.top, 8).padding(.bottom, 20)
            step(1, "Open the extensions page", browser?.extensionsPage ?? "") {
                Button("Open", action: openPage).buttonStyle(ShellButton(strong: true)).accessibilityLabel("Open the extensions page")
            }
            Hairline()
            step(2, "Turn on Developer mode", "The switch at the top right of that page") {}
            Hairline()
            step(3, "Drag the \(appName) folder onto the page", failed ? "Couldn’t prepare the folder" : "\(appName) shows the folder in Finder") {
                Button("Show folder") { if let folder { NSWorkspace.shared.activateFileViewerSelecting([folder]) } }
                    .buttonStyle(ShellButton()).disabled(folder == nil)
            }
            HStack(spacing: 12) {
                Button("Use a \(appName) window instead") { connector.useWindow() }.buttonStyle(.plain).foregroundStyle(Theme.secondary)
                Spacer(minLength: 0)
                Text("Waiting for \(name)").font(Theme.meta).foregroundStyle(Theme.secondary)
                Button("Cancel") { connector.cancelSetup() }.buttonStyle(ShellButton()).keyboardShortcut(.cancelAction)
            }.padding(.top, 20)
        }
        .font(Theme.body).foregroundStyle(Theme.primary)
        .padding(24).frame(width: 480).background(Theme.window)
        .onAppear(perform: prepare)
    }

    private func step(_ number: Int, _ title: String, _ detail: String, @ViewBuilder _ button: () -> some View) -> some View {
        HStack(spacing: 12) {
            Text("\(number)").font(Theme.metaMedium).monospacedDigit().foregroundStyle(Theme.secondary)
                .frame(width: 24, height: 24).background(Theme.control, in: Circle()).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.bodyMedium)
                Text(detail).font(Theme.meta).foregroundStyle(Theme.secondary).textSelection(.enabled)
            }.accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            button()
        }.frame(height: 56)
    }

    private func prepare() {
        // Previews and tests have no extension to copy and must not write anything.
        guard connector.browser is YourBrowser, let browser else { return }
        do { folder = try BrowserLink.shared.install(for: browser) } catch { failed = true }
    }

    private func openPage() {
        guard let browser, let page = URL(string: browser.extensionsPage),
              let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: browser.app) else { return }
        NSWorkspace.shared.open([page], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
    }
}
