import SwiftUI

/// How the cat stands. Lengths are in its 120 by 100 drawing box.
struct CatPose: Equatable, Sendable {
    enum Eyes: Sendable { case open, closed, happy }

    /// How far it has ducked: 0 is fully up, 59 leaves only the ear tips.
    var depth: Double
    var eyes = Eyes.open

    static let resting = 30.0
    /// Share left and depth at each level in the design. Straight lines join them.
    private static let levels: [(share: Double, depth: Double)] = [(0, 59), (0.2, 35), (0.4, 17), (0.6, 0)]

    init(depth: Double, eyes: Eyes = .open) { (self.depth, self.eyes) = (depth, eyes) }

    /// With no reading the cat rests at half height with its eyes closed.
    init(share: Double?) {
        if let share, !share.isNaN { self.init(depth: Self.depth(share)) } else { self.init(depth: Self.resting, eyes: .closed) }
    }

    static func depth(_ share: Double) -> Double {
        for (low, high) in zip(levels, levels.dropFirst()) where share < high.share {
            let along = max(0, share - low.share) / (high.share - low.share)
            return low.depth + (high.depth - low.depth) * along
        }
        return 0
    }
}

/// The cat with its eyes cut out. Fill with the even-odd rule and clip to the frame.
struct CatShape: Shape {
    var pose: CatPose
    var animatableData: Double {
        get { pose.depth }
        set { pose.depth = newValue }
    }

    static let body = SVGPath.parse("""
        M 20 130 C 20 98 21 76 24 58 L 27 25 C 27.6 19.5 32.6 18 36.4 21.8 L 48 33.6 C 55 38 67 38 74 33.6 \
        L 85 22.6 C 88.8 18.8 94 20.6 94.4 26 L 96 58 C 99 76 100 98 100 130 Z
        """)!
    /// The happy eyes as two lines, to be stroked
    static let smile = SVGPath.parse("M 50 62 Q 58 46 66 62 M 75 62 Q 83 46 91 62")!

    func path(in rect: CGRect) -> Path {
        var path = Self.body
        switch pose.eyes {
        case .open:
            // The eyes grow round between the "some" and "low" levels.
            let wide = min(max((pose.depth - 17) / 18, 0), 1)
            for x in [59, 83 + wide] {
                let rx = 7.6 + 1.6 * wide, ry = 10.4 - 1.2 * wide, y = 58 - 3 * wide
                path.addEllipse(in: CGRect(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry))
            }
        case .closed:
            for x in [59.0, 83] {
                path.addRoundedRect(in: CGRect(x: x - 8, y: 55, width: 16, height: 6), cornerSize: CGSize(width: 3, height: 3))
            }
        case .happy:
            path.addPath(Self.smile.strokedPath(StrokeStyle(lineWidth: 7)))
        }
        let scale = min(rect.width / 120, rect.height / 100)
        return path.applying(CGAffineTransform(translationX: rect.midX - 60 * scale, y: rect.maxY - 100 * scale)
            .scaledBy(x: scale, y: scale).translatedBy(x: 0, y: pose.depth))
    }
}
