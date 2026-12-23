import AppKit
import SwiftUI
import Testing
@testable import LimitsKit

@MainActor @Test(arguments: CatMood.allCases) func catFaceDraws(mood: CatMood) throws {
    let image = NSBitmapImageRep(cgImage: try #require(ImageRenderer(content: CatFace(mood: mood, size: 256)).cgImage))
    #expect(image.pixelsWide == 256)
    // The body is dark, the background is not, and there is white in the eyes
    let body = try #require(image.colorAt(x: 128, y: 240)?.usingColorSpace(.sRGB))
    let sky = try #require(image.colorAt(x: 128, y: 20)?.usingColorSpace(.sRGB))
    #expect(body.redComponent < 0.2 && sky.blueComponent + sky.redComponent > 0.9)
    var white = 0
    for y in stride(from: 130, to: 200, by: 2) { for x in stride(from: 80, to: 200, by: 2) {
        if let c = image.colorAt(x: x, y: y)?.usingColorSpace(.sRGB), min(c.redComponent, c.greenComponent, c.blueComponent) > 0.95 { white += 1 }
    } }
    #expect(white > 100)
    if let dir = ProcessInfo.processInfo.environment["FACES"] { try image.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/face-\(mood.rawValue).png")) }
}

@MainActor @Test(arguments: CatColor.allCases) func everyMoodSharesTheChosenColor(color: CatColor) throws {
    for mood in CatMood.allCases {
        // Redrawn in sRGB, because the renderer may use the screen's own colour space
        let drawn = try #require(ImageRenderer(content: CatFace(mood: mood, color: color, size: 100)).cgImage)
        var pixels = [UInt8](repeating: 0, count: 100 * 100 * 4)
        let context = try #require(CGContext(data: &pixels, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 400,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(drawn, in: CGRect(x: 0, y: 0, width: 100, height: 100))
        let at = (8 * 100 + 50) * 4
        let found = pixels[at..<at + 3].map(Int.init), wanted = [Int(color.hex >> 16 & 255), Int(color.hex >> 8 & 255), Int(color.hex & 255)]
        #expect(zip(found, wanted).allSatisfy { abs($0 - $1) <= 3 }, "\(mood) \(found) should be \(wanted)")
    }
}
