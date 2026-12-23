import SwiftUI

/// Reads the `d` attribute of an SVG path. Returns nil if any part of it is not valid.
enum SVGPath {
    static func parse(_ d: String) -> Path? {
        var scan = Scanner(d), path = Path()
        var at = CGPoint.zero, start = CGPoint.zero
        var control: CGPoint?  // last control point, for S and T
        var last: Character = " "

        while let command = scan.command() {
            let kind = Character(command.lowercased()), relative = command.isLowercase
            guard !path.isEmpty || kind == "m" else { return nil }
            if kind == "z" {
                path.closeSubpath()
                (at, control, last) = (start, nil, kind)
                continue
            }
            // A command letter can be followed by several sets of numbers.
            var first = true
            repeat {
                let origin = relative ? at : .zero
                func point() -> CGPoint? {
                    guard let x = scan.number(), let y = scan.number() else { return nil }
                    return CGPoint(x: origin.x + x, y: origin.y + y)
                }
                // Drawing on after Z starts a new part at the same point.
                if last == "z", kind != "m" { path.move(to: at) }
                var next: CGPoint?
                switch kind {
                case "m":
                    guard let p = point() else { return nil }
                    if first { path.move(to: p); start = p } else { path.addLine(to: p) }
                    at = p
                case "l":
                    guard let p = point() else { return nil }
                    path.addLine(to: p); at = p
                case "h":
                    guard let x = scan.number() else { return nil }
                    at.x = origin.x + x; path.addLine(to: at)
                case "v":
                    guard let y = scan.number() else { return nil }
                    at.y = origin.y + y; path.addLine(to: at)
                case "c", "s":
                    let c1: CGPoint? = kind == "c" ? point() : mirror("cs".contains(last) ? control : nil, at)
                    guard let c1, let c2 = point(), let p = point() else { return nil }
                    path.addCurve(to: p, control1: c1, control2: c2)
                    next = c2; at = p
                case "q", "t":
                    let c: CGPoint? = kind == "q" ? point() : mirror("qt".contains(last) ? control : nil, at)
                    guard let c, let p = point() else { return nil }
                    path.addQuadCurve(to: p, control: c)
                    next = c; at = p
                case "a":
                    guard let rx = scan.number(), let ry = scan.number(), let turn = scan.number(),
                          let large = scan.flag(), let sweep = scan.flag(), let p = point() else { return nil }
                    arc(&path, from: at, to: p, rx: abs(rx), ry: abs(ry), turn: turn * .pi / 180, large: large, sweep: sweep)
                    at = p
                default: return nil
                }
                (control, last, first) = (next, kind, false)
            } while scan.hasNumber
        }
        return scan.done && !path.isEmpty ? path : nil
    }

    private static func mirror(_ control: CGPoint?, _ at: CGPoint) -> CGPoint {
        control.map { CGPoint(x: 2 * at.x - $0.x, y: 2 * at.y - $0.y) } ?? at
    }

    /// Endpoint to centre conversion from the SVG specification, appendix B.2.4.
    private static func arc(_ path: inout Path, from a: CGPoint, to b: CGPoint, rx: Double, ry: Double,
                            turn: Double, large: Bool, sweep: Bool) {
        guard a != b else { return }
        guard rx > 0, ry > 0 else { path.addLine(to: b); return }
        let dx = (a.x - b.x) / 2, dy = (a.y - b.y) / 2
        let x = cos(turn) * dx + sin(turn) * dy, y = cos(turn) * dy - sin(turn) * dx
        let grow = max(1, sqrt(x * x / (rx * rx) + y * y / (ry * ry)))
        let rx = rx * grow, ry = ry * grow
        let d = rx * rx * y * y + ry * ry * x * x
        let k = (large == sweep ? -1.0 : 1.0) * sqrt(max(0, rx * rx * ry * ry - d) / d)
        let cx = k * rx * y / ry, cy = -k * ry * x / rx
        let from = atan2((y - cy) / ry, (x - cx) / rx)
        var sweepAngle = atan2((-y - cy) / ry, (-x - cx) / rx) - from
        if sweep, sweepAngle < 0 { sweepAngle += 2 * .pi }
        if !sweep, sweepAngle > 0 { sweepAngle -= 2 * .pi }

        let place = CGAffineTransform(translationX: (a.x + b.x) / 2, y: (a.y + b.y) / 2).rotated(by: turn)
            .translatedBy(x: cx, y: cy).scaledBy(x: rx, y: ry)
        let steps = max(1, Int((abs(sweepAngle) / (.pi / 2)).rounded(.up))), step = sweepAngle / Double(steps)
        let reach = 4 / 3 * tan(step / 4)
        for i in 0..<steps {
            let p = from + Double(i) * step, q = p + step
            path.addCurve(to: i == steps - 1 ? b : CGPoint(x: cos(q), y: sin(q)).applying(place),
                          control1: CGPoint(x: cos(p) - reach * sin(p), y: sin(p) + reach * cos(p)).applying(place),
                          control2: CGPoint(x: cos(q) + reach * sin(q), y: sin(q) - reach * cos(q)).applying(place))
        }
    }

    private struct Scanner {
        private let text: [UInt8]
        private var i = 0
        init(_ d: String) { text = Array(d.utf8) }

        private var next: UInt8? { i < text.count ? text[i] : nil }
        private static func digit(_ c: UInt8?) -> Bool { c.map { (48...57).contains($0) } ?? false }

        private mutating func skip(comma: Bool = true) {
            var seen = !comma
            while let c = next {
                if c == 44, !seen { seen = true } else if ![32, 9, 10, 12, 13].contains(c) { return }
                i += 1
            }
        }

        var done: Bool { mutating get { skip(comma: false); return next == nil } }
        var hasNumber: Bool {
            mutating get { skip(); return Self.digit(next) || next.map { [43, 45, 46].contains($0) } ?? false }
        }

        mutating func command() -> Character? {
            skip(comma: false)
            guard let c = next, "MmLlHhVvCcSsQqTtAaZz".utf8.contains(c) else { return nil }
            i += 1
            return Character(UnicodeScalar(c))
        }

        /// Numbers may touch: "1.5.5-2" is 1.5, 0.5 and -2.
        mutating func number() -> Double? {
            guard hasNumber else { return nil }
            let start = i
            if next == 43 || next == 45 { i += 1 }
            while Self.digit(next) { i += 1 }
            if next == 46 { i += 1; while Self.digit(next) { i += 1 } }
            if next == 69 || next == 101 {
                let mark = i
                i += 1
                if next == 43 || next == 45 { i += 1 }
                if Self.digit(next) { while Self.digit(next) { i += 1 } } else { i = mark }
            }
            return Double(String(decoding: text[start..<i], as: UTF8.self))
        }

        /// Arc flags are one digit and may touch what follows.
        mutating func flag() -> Bool? {
            skip()
            guard let c = next, c == 48 || c == 49 else { return nil }
            i += 1
            return c == 49
        }
    }
}
