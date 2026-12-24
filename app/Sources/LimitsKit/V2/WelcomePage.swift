import SwiftUI

/// First launch. The only page with a big cat.
struct WelcomePage: View {
    let shell: ShellModel

    var body: some View {
        VStack(spacing: 0) {
            WindowDragArea().frame(height: 52).accessibilityHidden(true)
            GeometryReader { space in
                ScrollView {
                    VStack(spacing: 0) {
                        AppIconArt(size: 128, background: shell.dashboard.prefs.catColor.color).padding(.bottom, 24)
                        Text("See what’s left on every AI tool").font(Theme.title).foregroundStyle(Theme.primary)
                            .frame(minHeight: 32)
                            .accessibilityAddTraits(.isHeader)
                        Text(appName + " keeps count in your menu bar, so you know before a tool runs out").font(Theme.body)
                            .foregroundStyle(Theme.secondary).padding(.top, 8)
                        Button("Get started") {
                            // The line about usage is right below
                            shell.dashboard.prefs.toldAboutUsage = true
                            shell.navigator.go(.connect)
                        }
                            .buttonStyle(ShellButton(strong: true)).keyboardShortcut(.defaultAction).padding(.top, 24)
                        Text("You sign in on each tool’s own page. Your readings stay on this Mac").font(Theme.meta)
                            .foregroundStyle(Theme.muted).padding(.top, 20)
                        Text(appName + " shares anonymous usage to help make it better. You can turn this off in Settings").font(Theme.meta)
                            .foregroundStyle(Theme.muted).padding(.top, 8)
                    }
                    .multilineTextAlignment(.center).padding(.horizontal, 24).padding(.bottom, 52)
                    .frame(maxWidth: .infinity, minHeight: space.size.height)
                }
            }
        }.background(Theme.window)
    }
}
