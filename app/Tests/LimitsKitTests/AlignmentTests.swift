import AppKit
import SwiftUI
import Testing
@testable import LimitsKit

/// The first and last row with something drawn between two columns, in points.
@MainActor private func rows(_ picture: NSBitmapImageRep, _ from: CGFloat, _ to: CGFloat, _ scale: CGFloat) -> (top: CGFloat, bottom: CGFloat)? {
    let filled = (0..<picture.pixelsHigh).filter { y in
        (Int(from * scale)..<min(picture.pixelsWide, Int(to * scale))).contains { x in
            guard let color = picture.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return false }
            return color.alphaComponent > 0.5 && color.brightnessComponent > 0.5
        }
    }
    guard let first = filled.first, let last = filled.last else { return nil }
    return (CGFloat(first) / scale, CGFloat(last + 1) / scale)
}

/// The cat's middle is level with the middle of the number beside it, as in the real menu bar button.
@Test @MainActor func catIsLevelWithTheNumber() throws {
    let button = NSButton(frame: NSRect(x: 0, y: 0, width: 80, height: 24))
    button.isBordered = false
    button.appearance = NSAppearance(named: .darkAqua)
    button.imagePosition = .imageLeading
    button.image = Cat.image(share: 0.8)
    button.contentTintColor = .white
    button.attributedTitle = NSAttributedString(string: " 80", attributes: [
        .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular), .foregroundColor: NSColor.white])
    let picture = try #require(button.bitmapImageRepForCachingDisplay(in: button.bounds))
    button.cacheDisplay(in: button.bounds, to: picture)
    let scale = CGFloat(picture.pixelsWide) / 80, used = button.cell!.cellSize.width, left = (80 - used) / 2
    let cat = try #require(rows(picture, left, left + 22, scale)), number = try #require(rows(picture, left + 26, 80, scale))
    let gap = (cat.top + cat.bottom - number.top - number.bottom) / 2
    #expect(abs(gap) <= 0.75, "cat \(cat), number \(number)")
}
