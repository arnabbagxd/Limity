import SwiftUI

/// The cat's mood in an alert. Figma: "Cat face" on the Components page.
enum CatMood: String, CaseIterable, Sendable {
    /// Low, used up, back again, a banked reset to use, signed out
    case worried, sad, happy, curious, asleep

    fileprivate var body: String {
        switch self {
        case .worried: "M 13.20 131.20 C 13.20 101.76 14.12 83.36 15.96 68.64 L 10.44 42.88 C 9.52 37.91 13.75 35.15 18.17 37.73 L 33.44 46.56 C 42.64 44.17 58.28 44.17 67.48 46.56 L 82.75 37.73 C 87.17 35.15 91.40 37.91 90.48 42.88 L 84.96 68.64 C 85.88 83.36 86.80 101.76 86.80 131.20 Z"
        case .sad: "M 13.20 131.20 C 13.20 107.28 13.66 90.72 15.96 76.00 L 5.47 68.09 C 1.24 64.59 2.16 59.07 7.31 57.60 L 23.32 53.00 C 29.76 47.11 39.88 45.09 50.46 45.09 C 61.04 45.09 71.16 47.11 77.60 53.00 L 93.61 57.60 C 98.76 59.07 99.68 64.59 95.45 68.09 L 84.96 76.00 C 86.43 90.72 86.80 107.28 86.80 131.20 Z"
        case .happy, .curious, .asleep: "M 13.20 131.20 C 13.20 101.76 14.12 81.52 16.88 64.96 L 19.64 34.60 C 20.19 29.54 24.79 28.16 28.29 31.66 L 38.96 42.51 C 45.40 46.56 56.44 46.56 62.88 42.51 L 73.00 32.39 C 76.50 28.90 81.28 30.55 81.65 35.52 L 83.12 64.96 C 85.88 81.52 86.80 101.76 86.80 131.20 Z"
        }
    }

    /// White lines, for closed eyes
    fileprivate var lines: [String] {
        switch self {
        case .happy: ["M 37.3 68.64 Q 44.66 53.92 52.02 68.64", "M 60.3 68.64 Q 67.66 53.92 75.02 68.64"]
        case .asleep: ["M 37 62 Q 44.5 68.5 52 62", "M 60 62 Q 67.5 68.5 75 62"]
        default: []
        }
    }

    fileprivate var whites: Path {
        switch self {
        case .worried: Self.ovals([(44, 64), (67, 64)], 9, 9.6)
        case .curious: Self.ovals([(48, 62), (70, 62)], 6.4, 8.8)
        case .sad: Self.path("M 34.5 67.5 L 52 59.5 C 54.5 66 52 75 44.5 76 C 38.5 76.6 34.8 73 34.5 67.5 Z M 76.5 67.5 L 59 59.5 C 56.5 66 59 75 66.5 76 C 72.5 76.6 76.2 73 76.5 67.5 Z")
        default: Path()
        }
    }

    fileprivate var pupils: Path {
        switch self {
        case .worried: Self.ovals([(44, 59.6), (67, 59.6)], 3.9, 4.4)
        case .curious: Self.ovals([(44.6, 57.6), (66.6, 57.6)], 3.6, 3.6)
        case .sad: Self.ovals([(45.5, 71), (65.5, 71)], 3.4, 3.8)
        default: Path()
        }
    }

    fileprivate static func path(_ d: String) -> Path { SVGPath.parse(d) ?? Path() }

    private static func ovals(_ centers: [(Double, Double)], _ rx: Double, _ ry: Double) -> Path {
        Path { p in for (x, y) in centers { p.addEllipse(in: CGRect(x: x - rx, y: y - ry, width: rx * 2, height: ry * 2)) } }
    }
}

/// The cat on its own, without a background. `top` is how much empty space above the ears to leave out, on a 100 point grid.
struct CatDrawing: View {
    static let ink = Color(.sRGB, red: 23 / 255, green: 24 / 255, blue: 26 / 255)
    let mood: CatMood
    var scale: CGFloat
    var top: CGFloat = 0
    var fur = CatDrawing.ink
    var eyes = Color.white

    var body: some View {
        Canvas { context, _ in
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: 0, y: -top)
            context.fill(CatMood.path(mood.body), with: .color(fur))
            context.fill(mood.whites, with: .color(eyes))
            context.fill(mood.pupils, with: .color(fur))
            for line in mood.lines {
                context.stroke(CatMood.path(line), with: .color(eyes), style: StrokeStyle(lineWidth: 6.6, lineCap: .round))
            }
        }.accessibilityHidden(true)
    }
}

struct CatFace: View {
    let mood: CatMood
    var color: CatColor = .orange
    var size: CGFloat = 48
    /// A white square instead of the person's color, for the pop-up with no tools
    var white = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: size * 58 / 256, style: .continuous)
        CatDrawing(mood: mood, scale: size / 100)
            .frame(width: size, height: size)
            .background(white ? Color.white : color.color)
            .clipShape(shape)
            // Keeps the white square visible on light glass
            .overlay { if white { shape.strokeBorder(Color.black.opacity(0.1), lineWidth: 1) } }
    }
}
