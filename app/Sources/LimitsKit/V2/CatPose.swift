import SwiftUI

/// How the cat stands. Lengths are in its 120 by 100 drawing box.
struct CatPose: Equatable, Sendable {
    enum Eyes: Sendable { case open, closed, happy, squeezed }

    /// How far it has ducked: 0 is fully up, 59 leaves only the ear tips.
    var depth: Double
    var eyes = Eyes.open
    /// How far each open eye has closed, from 0 to 1
    var leftLid = 0.0, rightLid = 0.0
    /// How far the eyes have moved sideways. Left is negative.
    var look = 0.0
    /// How far the right ear is raised
    var ear = 0.0
    /// How much shorter the whole cat is, as a share of its height
    var squash = 0.0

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

    /// Low enough that only the ear tips and at most a sliver of the eyes are left
    var hidesEyes: Bool { depth > 49 }

    /// A pose between this one and `end`, with the eyes of `end`. At 1 it is exactly `end`.
    func moved(to end: CatPose, by t: Double) -> CatPose {
        guard t < 1 else { return end }
        let eased = t * t * (3 - 2 * t)
        var pose = end
        for part in [\.depth, \.leftLid, \.rightLid, \.look, \.ear, \.squash] as [WritableKeyPath<CatPose, Double>] {
            pose[keyPath: part] = self[keyPath: part] + (end[keyPath: part] - self[keyPath: part]) * eased
        }
        return pose
    }
}

/// The small things the cat does while it waits.
enum CatMove: CaseIterable, Sendable {
    case blink, glance, wink, squeeze, smile

    struct Frame: Equatable, Sendable {
        var pose: CatPose
        var seconds: Double
    }
    struct Step: Sendable {
        var pose: CatPose
        /// Seconds to get there, then seconds to stay
        var ramp: Double, hold = 0.0
    }

    /// The key poses, starting from and ending at `rest`.
    func steps(from rest: CatPose) -> [Step] {
        func pose(_ change: (inout CatPose) -> Void) -> CatPose {
            var pose = rest
            change(&pose)
            return pose
        }
        let shut = pose { ($0.leftLid, $0.rightLid) = (1, 1) }
        return switch self {
        case .blink: [Step(pose: shut, ramp: 0.067, hold: 0.013), Step(pose: rest, ramp: 0.1)]
        case .glance: [Step(pose: pose { $0.look = -20 }, ramp: 0.133, hold: 0.9), Step(pose: rest, ramp: 0.133)]
        case .wink: [Step(pose: pose { ($0.rightLid, $0.ear) = (1, 5) }, ramp: 0.067, hold: 0.18), Step(pose: rest, ramp: 0.1)]
        case .squeeze:
            [Step(pose: pose { ($0.eyes, $0.leftLid, $0.rightLid, $0.squash) = (.squeezed, 1, 1, 0.08) }, ramp: 0.1, hold: 0.5),
             Step(pose: rest, ramp: 0.133)]
        case .smile:
            [Step(pose: pose { ($0.eyes, $0.leftLid, $0.rightLid) = (.happy, 1, 1) }, ramp: 0.067, hold: 0.8), Step(pose: rest, ramp: 0.1)]
        }
    }

    /// Everything to draw, at about 30 frames a second. A pose that stays is one long frame.
    func frames(from rest: CatPose) -> [Frame] {
        var from = rest, frames: [Frame] = []
        for step in steps(from: rest) {
            let count = max(1, Int((step.ramp * 30).rounded()))
            for i in 1...count {
                var pose = from.moved(to: step.pose, by: Double(i) / Double(count))
                // Special eyes only replace eyes that have closed.
                if i < count { pose.eyes = .open }
                frames.append(Frame(pose: pose, seconds: step.ramp / Double(count)))
            }
            frames[frames.count - 1].seconds += step.hold
            from = step.pose
        }
        return frames
    }
}

/// Decides what the cat does next. Mostly blinks, sometimes a glance, rarely a wink or a squeeze.
struct CatHabits {
    /// Other movements before the next wink or squeeze: about two minutes
    static let calm = 13
    private var last: CatMove?, lastSpecial: CatMove?
    private var sinceSpecial = 0

    /// `roll` returns a number from 0 up to 1.
    mutating func next(share: Double, roll: () -> Double) -> CatMove {
        let choice = roll()
        var move = CatMove.blink
        // Low counts as 20% or less, as shown to the person. A wink looks wrong with bad news.
        if (share * 100).rounded() > 20, sinceSpecial >= Self.calm, choice >= 0.9 {
            move = switch lastSpecial {
            case .wink: .squeeze
            case .squeeze: .wink
            default: roll() < 0.5 ? .wink : .squeeze
            }
        } else if choice < 0.2, last != .glance {
            move = .glance
        }
        if move == .wink || move == .squeeze { (lastSpecial, sinceSpecial) = (move, 0) } else { sinceSpecial += 1 }
        last = move
        return move
    }
}

/// The cat with its eyes cut out. Fill with the even-odd rule and clip to the frame.
struct CatShape: Shape {
    var pose: CatPose
    var animatableData: Double {
        get { pose.depth }
        set { pose.depth = newValue }
    }

    static let body = outline(ear: 0)
    /// `ear` raises the tip of the right ear.
    static func outline(ear: Double) -> Path {
        SVGPath.parse("""
            M 20 130 C 20 98 21 76 24 58 L 27 25 C 27.6 19.5 32.6 18 36.4 21.8 L 48 33.6 C 55 38 67 38 74 33.6 \
            L 85 \(22.6 - ear) C 88.8 \(18.8 - ear) 94 \(20.6 - ear) 94.4 \(26 - ear) L 96 58 C 99 76 100 98 100 130 Z
            """)!
    }
    /// The happy eyes as two lines, to be stroked
    static let smile = SVGPath.parse("M 50 62 Q 58 46 66 62 M 75 62 Q 83 46 91 62")!
    /// Eyes squeezed tight, as an outline. Merged so the corners don't cancel out under the even-odd rule.
    static let squeeze = Path(SVGPath.parse("M 50 50.5 L 63 58 L 50 65.5 M 89 50.5 L 76 58 L 89 65.5")!
        .strokedPath(StrokeStyle(lineWidth: 6.4, lineCap: .round, lineJoin: .round)).cgPath.normalized(using: .winding))

    func path(in rect: CGRect) -> Path {
        var path = pose.ear == 0 ? Self.body : Self.outline(ear: pose.ear)
        switch pose.eyes {
        case .open:
            // The eyes grow round between the "some" and "low" levels.
            let wide = min(max((pose.depth - 17) / 18, 0), 1)
            for (x, lid) in [(59, pose.leftLid), (83 + wide, pose.rightLid)] {
                let rx = 7.6 + 1.6 * wide, ry = 10.4 - 1.2 * wide, y = 58 - 3 * wide
                if lid == 0 {
                    path.addEllipse(in: CGRect(x: x + pose.look - rx, y: y - ry, width: 2 * rx, height: 2 * ry))
                } else {
                    // Closes from an oval into the line of a shut eye
                    func mix(_ open: Double, _ shut: Double) -> Double { open + (shut - open) * lid }
                    let w = mix(rx, 8), h = mix(ry, 3), middle = mix(y, 58)
                    path.addRoundedRect(in: CGRect(x: x + pose.look - w, y: middle - h, width: 2 * w, height: 2 * h),
                                        cornerSize: CGSize(width: mix(rx, 3), height: h), style: .circular)
                }
            }
        case .closed:
            for x in [59.0, 83] {
                path.addRoundedRect(in: CGRect(x: x - 8, y: 55, width: 16, height: 6), cornerSize: CGSize(width: 3, height: 3))
            }
        case .happy:
            path.addPath(Self.smile.strokedPath(StrokeStyle(lineWidth: 7)))
        case .squeezed:
            path.addPath(Self.squeeze)
        }
        let scale = min(rect.width / 120, rect.height / 100)
        let place = CGAffineTransform(translationX: rect.midX - 60 * scale, y: rect.maxY - 100 * scale)
            .scaledBy(x: scale, y: scale).translatedBy(x: 0, y: pose.depth)
        guard pose.squash != 0 else { return path.applying(place) }
        // Shorter and a little wider, with its feet where they were
        let squash = CGAffineTransform(translationX: 60, y: 100).scaledBy(x: 1 + pose.squash / 2, y: 1 - pose.squash).translatedBy(x: -60, y: -100)
        return path.applying(squash.concatenating(place))
    }
}
