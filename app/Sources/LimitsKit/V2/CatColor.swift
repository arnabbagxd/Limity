import SwiftUI

/// The background behind the cat, in the app icon and in alerts. Orange is the brand default.
enum CatColor: String, CaseIterable, Identifiable, Sendable {
    case orange, yellow, lime, blue, pink, gray

    var id: String { rawValue }
    var name: String { rawValue.capitalized }

    var hex: UInt32 {
        switch self {
        case .orange: 0xff9d4d
        case .yellow: 0xffd23f
        case .lime: 0xc4f04c
        case .blue: 0x7cc7ff
        case .pink: 0xff9ec4
        case .gray: 0xb8b9c2
        }
    }

    var color: Color {
        Color(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}
