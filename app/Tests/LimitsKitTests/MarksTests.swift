import AppKit
import SwiftUI
import Testing
@testable import LimitsKit

@Suite struct MarksTests {
    private func ends(_ d: String) -> CGPoint? { SVGPath.parse(d)?.currentPoint }
    private func near(_ a: CGRect?, _ b: CGRect, _ slack: Double = 0.01) -> Bool {
        guard let a else { return false }
        return abs(a.minX - b.minX) < slack && abs(a.minY - b.minY) < slack && abs(a.maxX - b.maxX) < slack && abs(a.maxY - b.maxY) < slack
    }

    @Test func numbersCanTouch() {
        #expect(ends("M1.5.5-2-.25") == CGPoint(x: -2, y: -0.25))
        #expect(ends("M1e1,2E-1L+3 4") == CGPoint(x: 3, y: 4))
        #expect(ends(" M 0 0\n\tL 1 , 2 ") == CGPoint(x: 1, y: 2))
    }

    @Test func relativeMatchesAbsolute() {
        let pairs = [
            ("M1 1 3 1 3 4z", "m1 1 2 0 0 3Z"),
            ("M1 1H5V4L2 3", "m1 1h4v3l-3-1"),
            ("M1 1C1 2 3 4 5 5S8 6 9 9", "m1 1c0 1 2 3 4 4s3 1 4 4"),
            ("M1 1Q3 3 5 1T9 1", "m1 1q2 2 4 0t4 0"),
            ("M2 2L4 2ZL2 5", "m2 2l2 0zl0 3"),
            ("M0 5A5 5 0 0 1 10 5", "m0 5a5 5 0 0110 0")
        ]
        for (a, b) in pairs { #expect(SVGPath.parse(a) != nil && SVGPath.parse(a) == SVGPath.parse(b), "\(a)") }
    }

    @Test func smoothCurvesMirrorTheLastControlPoint() {
        #expect(SVGPath.parse("M0 0C0 1 2 3 4 4S7 7 8 8") == SVGPath.parse("M0 0C0 1 2 3 4 4C6 5 7 7 8 8"))
        #expect(SVGPath.parse("M0 0L4 4S7 7 8 8") == SVGPath.parse("M0 0L4 4C4 4 7 7 8 8"))
        #expect(SVGPath.parse("M0 0Q2 2 4 0T8 0") == SVGPath.parse("M0 0Q2 2 4 0Q6 -2 8 0"))
    }

    @Test func arcs() {
        let upper = SVGPath.parse("M0 5A5 5 0 0 1 10 5"), lower = SVGPath.parse("M0 5A5 5 0 0 0 10 5")
        #expect(near(upper?.boundingRect, CGRect(x: 0, y: 0, width: 10, height: 5)))
        #expect(near(lower?.boundingRect, CGRect(x: 0, y: 5, width: 10, height: 5)))
        // Three quarters of a circle, then one that is too small and has to grow
        #expect(near(SVGPath.parse("M5 0A5 5 0 1 1 0 5")?.boundingRect, CGRect(x: 0, y: 0, width: 10, height: 10)))
        #expect(near(SVGPath.parse("M0 5A1 1 0 0 1 10 5")?.boundingRect, CGRect(x: 0, y: 0, width: 10, height: 5)))
        // Turned a quarter, so the radii swap
        #expect(near(SVGPath.parse("M0 5A2 5 90 0 1 10 5")?.boundingRect, CGRect(x: 0, y: 3, width: 10, height: 2)))
        #expect(ends("M0 0A0 5 0 0 1 3 3") == CGPoint(x: 3, y: 3))
    }

    @Test func badPathsAreRefused() {
        for d in ["", "L1 1", "M1", "M1 1L2", "M0 0X1 1", "M0 0A1 1 0 2 1 3 3", "M0 0 1", "M0 0L1 1 !"] { #expect(SVGPath.parse(d) == nil, "\(d)") }
    }

    @Test func everyToolHasALogoInItsBox() {
        for service in Service.allCases {
            let box = LogoShape(service: service).path(in: CGRect(x: 0, y: 0, width: 20, height: 20)).boundingRect
            #expect(max(box.width, box.height) > 15, "\(service)")
            #expect(CGRect(x: -0.5, y: -0.5, width: 21, height: 21).contains(box), "\(service)")
        }
    }

    @Test @MainActor func catImages() {
        for share in [nil, 0, 0.1, 0.35, 0.7, 1, -1, 2, .nan] as [Double?] {
            for image in [Cat.image(share: share)] + [.open, .closed, .happy].map({ Cat.image(CatPose(depth: CatPose(share: share).depth, eyes: $0)) }) {
                #expect(image.size == NSSize(width: 22, height: 18) && image.isTemplate)
            }
        }
    }

    @Test @MainActor func menuBarLogos() throws {
        for service in Service.allCases {
            let image = LogoImage.image(service)
            #expect(image.size == NSSize(width: 18, height: 18) && image.isTemplate && image === LogoImage.image(service))
            let box = LogoImage.path(service, in: CGRect(x: 0, y: 0, width: 18, height: 18)).boundingBoxOfPath
            #expect(abs(max(box.width, box.height) - 16) < 0.01, "\(service) \(box)")
            #expect(near(CGRect(x: box.midX, y: box.midY, width: 0, height: 0), CGRect(x: 9, y: 9, width: 0, height: 0)), "\(service)")
        }
    }

    @Test func lessLeftNeverStandsHigher() {
        let depths = stride(from: 0.0, through: 1, by: 0.005).map(CatPose.depth)
        #expect(zip(depths, depths.dropFirst()).allSatisfy { $0 >= $1 && $0 - $1 < 1 })
        #expect([0, 0.2, 0.4, 0.6, 1].map(CatPose.depth) == [59, 35, 17, 0, 0])
        #expect(CatPose.depth(-1) == 59 && CatPose.depth(2) == 0)
        #expect(CatPose(share: nil) == CatPose(depth: 30, eyes: .closed))
    }

    @Test func onlyEarTipsShowAtZero() {
        #expect(cells(CatPose(share: 0)) < cells(CatPose(share: 1)) * 0.25)
        #expect(cells(CatPose(share: 0)) > 0)
    }

    /// Eyes are holes, so covering them must leave fewer filled points.
    @Test func eyesAreCutOut() {
        let shape = CatShape(pose: CatPose(share: 1)).path(in: CGRect(x: 0, y: 0, width: 120, height: 100))
        // Not at 58, the height of several corners: macOS 26 miscounts there.
        #expect(!shape.contains(CGPoint(x: 59, y: 56), eoFill: true) && !shape.contains(CGPoint(x: 83, y: 56), eoFill: true))
        #expect(shape.contains(CGPoint(x: 71, y: 56), eoFill: true))
    }

    private func cells(_ pose: CatPose) -> Double {
        let path = CatShape(pose: pose).path(in: CGRect(x: 0, y: 0, width: 120, height: 100))
        var count = 0.0
        for x in stride(from: 1.0, to: 120, by: 2) { for y in stride(from: 1.0, to: 100, by: 2) {
            if path.contains(CGPoint(x: x, y: y), eoFill: true) { count += 1 }
        } }
        return count
    }
}

@MainActor @Suite(.serialized) struct CatAnimatorTests {
    private final class Frames { var count = 0 }

    private func make(gap: ClosedRange<Double> = 60...60, reduce: Bool = false) -> (CatAnimator, Frames) {
        let frames = Frames()
        return (CatAnimator(blinkGap: gap, reduceMotion: { reduce }) { _ in frames.count += 1 }, frames)
    }
    private func wait(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }
    /// Other tests share the main thread, so wait for the result instead of a fixed time.
    private func until(_ met: () -> Bool) async throws -> Bool {
        for _ in 0..<200 where !met() { try await wait(0.05) }
        return met()
    }

    @Test func glidesThenStops() async throws {
        let (cat, frames) = make()
        cat.update(share: 0.5)
        #expect(frames.count == 1 && !cat.moving)
        cat.update(share: 0.3)
        #expect(cat.moving)
        #expect(try await until { !cat.moving })
        let settled = frames.count
        #expect(settled > 1)
        try await wait(0.3)
        cat.update(share: 0.3)
        #expect(frames.count == settled && !cat.moving)
    }

    @Test func blinksShutAndOpen() async throws {
        let (cat, frames) = make(gap: 0.1...0.1)
        cat.update(share: 1)
        #expect(try await until { frames.count >= 3 })
        cat.pause()
        let paused = frames.count
        try await wait(0.5)
        #expect(frames.count == paused)
        cat.resume()
        #expect(try await until { frames.count > paused })
    }

    @Test func resetPopsUpThenSettles() async throws {
        let (cat, frames) = make()
        cat.update(share: 0.1)
        cat.update(share: nil)
        cat.update(share: 0.5)
        let start = ContinuousClock.now
        #expect(try await until { !cat.moving })
        // Longer than a plain glide, because the happy face stays for a moment
        #expect(ContinuousClock.now - start > .seconds(1.4))
        #expect(frames.count > 3)
    }

    @Test func plainFramesWhenStill() async throws {
        for (cat, frames) in [make(gap: 0.05...0.05, reduce: true), make(gap: 0.05...0.05)] {
            cat.enabled = false
            cat.update(share: 0.1)
            let first = frames.count
            cat.update(share: 0.9)
            #expect(!cat.moving)
            try await wait(0.4)
            #expect(frames.count == first + 1)
        }
    }

    @Test func letsGo() async throws {
        weak var gone: CatAnimator?
        do {
            let (cat, _) = make(gap: 0.05...0.05)
            cat.update(share: 1)
            gone = cat
        }
        #expect(try await until { gone == nil })
    }
}
