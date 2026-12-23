import AppKit
import SwiftUI

/// Colours and type taken from the Figma file. Views use only these.
enum Theme {
    static let desktop = pair(0x0c0c0d, 0xdcdcde), window = pair(0x19191b, 0xfafafa)
    static let raised = pair(0x242427, 0xffffff), control = pair(0x2e2e32, 0xececee), selected = pair(0x46464c, 0xffffff)
    static let hairline = pair(0xededed, 0x171717, 0.09, 0.09), lineStrong = pair(0xededed, 0x171717, 0.18, 0.18)
    static let primary = pair(0xededed, 0x171717), secondary = pair(0xa9a9ae, 0x525256), muted = pair(0x8c8c92, 0x5f5f64)
    static let track = pair(0xededed, 0x171717, 0.13, 0.11), level = pair(0xdcdce0, 0x2b2b2e)
    /// The selected tab on the glass popover, always lighter than the bar it sits on
    static let glassSelected = pair(0xededed, 0xffffff, 0.1, 1)
    /// A row being dragged over the glass
    static let glassLifted = pair(0x505054, 0xffffff)
    static let lowFill = pair(0xf58a35, 0xdd6510), lowText = pair(0xff9f54, 0xae4a05)
    static let action = pair(0xededed, 0x1d1d1f), actionText = pair(0x19191b, 0xfafafa)

    static let title = Font.system(size: 26, weight: .medium), heading = Font.system(size: 15, weight: .semibold)
    static let figure = Font.system(size: 18, weight: .medium)
    static let body = Font.system(size: 13), bodyMedium = Font.system(size: 13, weight: .medium)
    static let meta = Font.system(size: 12), metaMedium = Font.system(size: 12, weight: .medium)

    private static func pair(_ dark: Int, _ light: Int, _ darkAlpha: Double = 1, _ lightAlpha: Double = 1) -> Color {
        Color(nsColor: NSColor(name: nil) { look in
            let isDark = look.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255,
                           blue: Double(hex & 255) / 255, alpha: isDark ? darkAlpha : lightAlpha)
        })
    }
}

/// The level bar used everywhere. Orange at 20% or less.
struct LevelBar: View {
    let share: Double
    var dimmed = false
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.track)
                if share > 0 {
                    Capsule().fill(share <= 0.2 ? Theme.lowFill : Theme.level).opacity(dimmed ? 0.4 : 1)
                        .frame(width: max(4, proxy.size.width * share))
                }
            }
        }.frame(height: 4).accessibilityHidden(true)
    }
}
