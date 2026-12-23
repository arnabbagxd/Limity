import AppKit
import SwiftUI

/// Colors for the menu bar popover. It has no background of its own: NSPopover supplies the Mac's glass, and
/// painting anything over it makes it look flat. Text uses the system label colors, which macOS adjusts to the glass,
/// to Reduce Transparency and to Increase Contrast. The other windows are solid and use Theme.
enum Glass {
    static let primary = Color.primary, secondary = Color.secondary
    static let muted = Color(nsColor: .tertiaryLabelColor), line = Color(nsColor: .separatorColor)
    /// Buttons, and the bar behind the tabs
    static let control = Color.primary.opacity(0.12), pressed = Color.primary.opacity(0.2)
}
