import AppKit
import SwiftUI

/// Colors for the menu bar pop-up. It has no background of its own: MenuPanel supplies the Mac's glass, and painting
/// anything over it makes it look flat. Text uses the system label colors, which macOS adjusts to the glass,
/// to Reduce Transparency and to Increase Contrast. The other windows are solid and use Theme.
enum Glass {
    static let primary = Color.primary, secondary = Color.secondary
    static let muted = Color(nsColor: .tertiaryLabelColor), line = Color(nsColor: .separatorColor)
    /// Buttons, and the bar behind the tabs
    static let control = Color.primary.opacity(0.12), pressed = Color.primary.opacity(0.2)
}

/// A divider that stops short of the edges, as in Apple's own panels.
struct GlassLine: View {
    var body: some View { Glass.line.frame(height: 1).padding(.horizontal, 12).accessibilityHidden(true) }
}

/// The rounded highlight behind the row under the pointer
struct GlassHover: View {
    var body: some View { RoundedRectangle(cornerRadius: 10).fill(Glass.primary.opacity(0.08)).padding(.horizontal, 5).padding(.vertical, 1) }
}
