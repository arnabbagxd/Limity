import SwiftUI

/// Draws AppIconArt at every icon size. Run by make-icon.sh.
@main struct MakeIcon {
    @MainActor static func main() throws {
        let folder = URL(filePath: CommandLine.arguments[1])
        for points in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let name = "icon_\(points)x\(points)" + (scale == 2 ? "@2x" : "") + ".png"
                try png(points * scale).write(to: folder.appending(path: name))
            }
        }
    }

    /// macOS icons fill 824 of 1024. Rounded up to an even number of pixels, so small sizes get sharp, equal margins.
    @MainActor static func png(_ pixels: Int) throws -> Data {
        let side = CGFloat(pixels), art = (side * 824 / 1024 / 2).rounded(.up) * 2
        let renderer = ImageRenderer(content: AppIconArt(size: art).frame(width: side, height: side))
        renderer.colorMode = .nonLinear
        guard let image = renderer.cgImage,
              let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        return data
    }
}
