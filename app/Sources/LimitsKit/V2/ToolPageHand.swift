import SwiftUI

/// The page of a tool the person fills in. It never shows a forecast, because nothing is measured.
struct ToolPageHand: View {
    let shell: ShellModel
    let tool: HandTool
    @State private var updating = false
    @State private var removing = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        let dashboard = shell.dashboard, now = dashboard.now, window = tool.window(now)
        VStack(spacing: 0) {
            PageBar(title: tool.name)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ToolPageHeader(text: ToolPageText(tool, now: now)) {
                        Button("Update") { updating = true }.buttonStyle(ShellButton(strong: true)).fixedSize()
                            .accessibilityLabel("Update \(tool.name)")
                            .popover(isPresented: $updating, arrowEdge: .bottom) {
                                HandPopoverForm(tool: tool, now: now, save: { dashboard.save($0); updating = false }, cancel: { updating = false })
                            }
                    }
                    if let window {
                        ToolPageLimits(windows: [window], now: now, note: tool.period == .never ? HandWords.reset(tool, now: now) : nil)
                    } else { Hairline() }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Entered by you").font(Theme.heading).foregroundStyle(Theme.primary).accessibilityAddTraits(.isHeader)
                        Text("\(appName) can’t read this tool, so it isn’t counted in the combined number")
                            .font(Theme.body).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                    }.padding(EdgeInsets(top: 24, leading: 24, bottom: 16, trailing: 24))
                    HStack(spacing: 8) {
                        if let link = ToolPageText.usagePage(tool) { Button("Open usage page") { openURL(link) } }
                        Button("Edit") { shell.navigator.go(.addTool(tool.id)) }.accessibilityLabel("Edit \(tool.name)")
                        Button("Remove") { removing = true }.accessibilityLabel("Remove \(tool.name)")
                    }.buttonStyle(ShellButton()).padding(.horizontal, 24).padding(.bottom, 24)
                    Hairline()
                }
            }.scrollBounceBehavior(.basedOnSize)
        }
        .confirmationDialog("Remove \(tool.name)?", isPresented: $removing) {
            Button("Remove", role: .destructive) {
                dashboard.remove(tool)
                shell.navigator.go(.overview)
            }
        } message: { Text("The numbers you entered are deleted") }
    }
}
