import AppKit
import SwiftUI

/// The logo of a tool, in one colour.
struct ToolMark: View {
    let service: Service
    var size: CGFloat = 20

    var body: some View {
        LogoShape(service: service).fill(Theme.primary, style: FillStyle(eoFill: true))
            .frame(width: size, height: size).accessibilityHidden(true)
    }
}

struct LogoShape: Shape {
    let service: Service

    func path(in rect: CGRect) -> Path {
        (Self.paths[service] ?? Path()).applying(.init(scaleX: rect.width / 20, y: rect.height / 20))
    }

    static let paths: [Service: Path] = Dictionary(uniqueKeysWithValues: Service.allCases.map { service in
        var path = SVGPath.parse(source(service)) ?? Path()
        // Shares the library's drawing, which is in a 24 by 24 box.
        if service == .copilot { path = path.applying(.init(scaleX: 20 / 24, y: 20 / 24)) }
        if service == .duet {
            // The design thickens this thin mark with a 0.5 outline. Merged so it stays one shape.
            let outline = path.cgPath.copy(strokingWithWidth: 0.5, lineCap: .butt, lineJoin: .round, miterLimit: 4)
            path = Path(path.cgPath.normalized(using: .evenOdd).union(outline))
        }
        return (service, path)
    })

    private static func source(_ service: Service) -> String {
        switch service {
        case .claude: MarkLogos.claude
        case .duet: MarkLogos.duet
        case .codex: MarkLogos.codex
        case .antigravity: MarkLogos.antigravity
        case .gemini: MarkLogos.gemini
        case .muse: MarkLogos.muse
        case .grok: MarkLogos.grok
        case .copilot: String((LibraryData.logos["github-copilot"] ?? "").dropFirst())
        }
    }
}

/// The menu bar cat. It ducks lower as `share` falls and only its ear tips show at 0.
enum Cat {
    /// Always this size, so the number beside the cat never moves.
    static let size = NSSize(width: 22, height: 18)
    /// Room under the cat, so its middle is level with the middle of the number
    static let lift: CGFloat = 2

    /// Template image, 18 pt high.
    @MainActor static func image(share: Double?) -> NSImage { image(CatPose(share: share)) }

    static func image(_ pose: CatPose) -> NSImage {
        // AppKit may draw this off the main thread, once for each screen scale.
        let image = NSImage(size: size, flipped: true) { @Sendable rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let place = rect.offsetBy(dx: 0, dy: -lift)
            context.clip(to: place)
            context.addPath(CatShape(pose: pose).path(in: place).cgPath)
            context.setFillColor(.black)
            context.fillPath(using: .evenOdd)
            return true
        }
        image.isTemplate = true
        return image
    }
}

/// A tool's logo for the menu bar, in place of the cat.
@MainActor enum LogoImage {
    nonisolated static let size = NSSize(width: 18, height: 18)
    private static var made: [Service: NSImage] = [:]

    /// Template image, 18 pt high with a 16 pt logo in the middle.
    static func image(_ service: Service) -> NSImage {
        if let known = made[service] { return known }
        let image = NSImage(size: size, flipped: true) { @Sendable rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            context.addPath(path(service, in: rect))
            context.setFillColor(.black)
            context.fillPath(using: .evenOdd)
            return true
        }
        image.isTemplate = true
        made[service] = image
        return image
    }

    nonisolated static func path(_ service: Service, in rect: CGRect) -> CGPath {
        let path = LogoShape(service: service).path(in: CGRect(x: 0, y: 0, width: 20, height: 20)).cgPath
        let box = path.boundingBoxOfPath, scale = 16 / max(box.width, box.height)
        var fit = CGAffineTransform(translationX: rect.midX, y: rect.midY).scaledBy(x: scale, y: scale).translatedBy(x: -box.midX, y: -box.midY)
        return path.copy(using: &fit) ?? path
    }
}

/// The cat for use inside windows, at any size. It keeps the 6 to 5 shape of its box.
struct CatView: View {
    var share: Double?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(share: Double?) { self.share = share }

    var body: some View {
        CatShape(pose: CatPose(share: share)).fill(Theme.primary, style: FillStyle(eoFill: true))
            .aspectRatio(1.2, contentMode: .fit).clipped()
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: share)
            .accessibilityHidden(true)
    }
}
