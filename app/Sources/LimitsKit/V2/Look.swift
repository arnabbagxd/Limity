import AppKit
import SwiftUI

/// Light, dark, or whatever the Mac uses.
enum Look: String, CaseIterable {
    case mac = "Same as Mac", light = "Light", dark = "Dark"

    var appearance: NSAppearance? {
        switch self {
        case .mac: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }

    /// Keeps every window of the app in the chosen look, also those already open. The menu bar gives its items
    /// their own look, so the cat stays readable there.
    @MainActor static func follow(_ prefs: Prefs) {
        withObservationTracking {
            NSApp.appearance = prefs.look.appearance
        } onChange: { [weak prefs] in
            Task { @MainActor in if let prefs { follow(prefs) } }
        }
    }
}

/// A few short choices side by side, one of them chosen.
struct SegmentPicker<Choice: Hashable>: View {
    let label: String
    let choices: [Choice]
    @Binding var chosen: Choice
    let name: (Choice) -> String
    var spoken: ((Choice) -> String)?

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices, id: \.self) { choice in
                let selected = chosen == choice
                Button { chosen = choice } label: {
                    Text(name(choice)).font(Theme.bodyMedium)
                        .foregroundStyle(selected ? Theme.primary : Theme.secondary)
                        .padding(.horizontal, 14).frame(height: 24)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 6).fill(Theme.selected).shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(spoken?(choice) ?? name(choice))
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
        .padding(2)
        .background(Theme.control, in: RoundedRectangle(cornerRadius: 8))
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
    }
}
