import SwiftUI

/// The app icon drawing: the happy black cat on orange by default, the same cat as in the menu bar.
/// `scripts/make-icon.sh` also compiles this file, so keep it free of Theme.
struct AppIconArt: View {
    var size: CGFloat = 64
    var background = Color(.sRGB, red: 1, green: 157 / 255, blue: 77 / 255)

    var body: some View {
        ZStack {
            background
            Art(path: CatShape.body).fill(Color(.sRGB, red: 23 / 255, green: 24 / 255, blue: 26 / 255))
            // Moved left so the right eye has room inside the face
            Art(path: CatShape.smile, shift: -3.5).stroke(.white, style: StrokeStyle(lineWidth: size * 0.066, lineCap: .round))
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: size * 58 / 256, style: .continuous))
        .accessibilityHidden(true)
    }

    /// Places the menu bar cat in the 100 by 100 icon box.
    private struct Art: Shape {
        let path: Path
        var shift = 0.0
        func path(in rect: CGRect) -> Path {
            path.applying(CGAffineTransform(scaleX: rect.width / 100, y: rect.height / 100)
                .translatedBy(x: 50 + shift, y: 30).scaledBy(x: 0.92, y: 0.92).translatedBy(x: -60, y: -20))
        }
    }
}
