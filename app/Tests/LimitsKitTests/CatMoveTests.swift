import AppKit
import SwiftUI
import Testing
@testable import LimitsKit

@Suite struct CatMoveTests {
    private let rests = [0.1, 0.3, 0.7].map { CatPose(share: $0) }

    @Test func everyMoveEndsAtRestAndIsCalm() {
        for rest in rests { for move in CatMove.allCases {
            let frames = move.frames(from: rest)
            #expect(frames.last?.pose == rest)
            #expect(frames.dropLast().allSatisfy { $0.pose != rest })
            // About 30 a second at most
            #expect(frames.allSatisfy { $0.seconds > 0.032 })
            #expect(frames.count <= 9)
        } }
    }

    @Test func timings() {
        func length(_ move: CatMove) -> Double { move.frames(from: CatPose(share: 1)).reduce(0) { $0 + $1.seconds } }
        #expect(abs(length(.blink) - 0.18) < 0.01)
        #expect(abs(length(.wink) - 0.35) < 0.01)
        let held = CatMove.squeeze.frames(from: CatPose(share: 1)).filter { $0.pose.eyes == .squeezed }.map(\.seconds).reduce(0, +)
        #expect(abs(held - 0.5) < 0.05)
    }

    @Test func eachMoveChangesOnlyWhatItShould() {
        let rest = CatPose(share: 1)
        let blink = CatMove.blink.frames(from: rest).map(\.pose)
        #expect(blink.allSatisfy { $0.leftLid == $0.rightLid } && blink.contains { $0.leftLid == 1 } && blink.contains { (0.1..<0.9).contains($0.leftLid) })
        let wink = CatMove.wink.frames(from: rest).map(\.pose)
        #expect(wink.allSatisfy { $0.leftLid == 0 } && wink.contains { $0.rightLid == 1 })
        let glance = CatMove.glance.frames(from: rest).map(\.pose)
        #expect(glance.allSatisfy { $0.leftLid == 0 && $0.rightLid == 0 } && glance.contains { $0.look != 0 })
        #expect(CatMove.squeeze.frames(from: rest).contains { $0.pose.squash > 0 && $0.pose.eyes == .squeezed })
        #expect(CatMove.smile.frames(from: rest).contains { $0.pose.eyes == .happy })
    }

    @Test func restingDrawingIsUnchanged() {
        let box = CGRect(x: 0, y: 0, width: 120, height: 100)
        for depth in [0.0, 17, 26, 35] {
            // The drawing from before the cat could wink
            var path = SVGPath.parse("""
                M 20 130 C 20 98 21 76 24 58 L 27 25 C 27.6 19.5 32.6 18 36.4 21.8 L 48 33.6 C 55 38 67 38 74 33.6 \
                L 85 22.6 C 88.8 18.8 94 20.6 94.4 26 L 96 58 C 99 76 100 98 100 130 Z
                """)!
            let wide = min(max((depth - 17) / 18, 0), 1)
            for x in [59, 83 + wide] {
                let rx = 7.6 + 1.6 * wide, ry = 10.4 - 1.2 * wide, y = 58 - 3 * wide
                path.addEllipse(in: CGRect(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry))
            }
            #expect(CatShape(pose: CatPose(depth: depth)).path(in: box) == path.applying(.init(translationX: 0, y: depth)))
        }
    }

    @Test func imageNeverChangesSizeAndNothingLeavesIt() {
        let box = CGRect(x: 0, y: 0, width: 120, height: 100)
        for rest in rests { for move in CatMove.allCases { for frame in move.frames(from: rest) {
            #expect(Cat.image(frame.pose).size == Cat.image(rest).size)
            let drawn = CatShape(pose: frame.pose).path(in: box).boundingRect
            #expect(drawn.minX >= 0 && drawn.maxX <= 120 && drawn.minY >= 0)
        } } }
    }

    // MARK: Habits

    /// Repeatable numbers from 0 up to 1
    private final class Dice {
        private var state: UInt64
        init(_ seed: UInt64) { state = seed }
        func roll() -> Double {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return Double(state >> 33) / Double(1 << 31)
        }
    }
    private func moves(share: Double, count: Int = 5000) -> [CatMove] {
        var habits = CatHabits()
        let dice = Dice(7)
        return (0..<count).map { _ in habits.next(share: share, roll: dice.roll) }
    }

    @Test func mostlyBlinksAndRarelySpecial() {
        let all = moves(share: 0.8), special = all.indices.filter { all[$0] == .wink || all[$0] == .squeeze }
        #expect(Double(all.count { $0 == .blink }) > 0.7 * Double(all.count))
        #expect(all.contains(.glance) && !all.contains(.smile))
        #expect(special.count > 100 && special[0] >= CatHabits.calm)
        for (a, b) in zip(special, special.dropFirst()) { #expect(all[a] != all[b] && b - a > CatHabits.calm) }
        for (a, b) in zip(all, all.dropFirst()) where a != .blink { #expect(a != b) }
        // At 9 seconds each that is one every few minutes
        #expect((13...35).contains(all.count / special.count))
    }

    @Test func onlyBlinksAndGlancesWhenLow() {
        for share in [0.1, 0.2, 0.204] { #expect(Set(moves(share: share)) == [.blink, .glance]) }
        #expect(Set(moves(share: 0.21)) == [.blink, .glance, .wink, .squeeze])
    }
}

@MainActor @Suite(.serialized) struct CatFidgetTests {
    @MainActor private final class Log {
        var poses: [CatPose] = []
        weak var cat: CatAnimator?
    }
    private func make(gap: Double = 0.05, reduce: Bool = false, roll: Double = 0.5) -> (CatAnimator, Log) {
        let log = Log()
        let cat = CatAnimator(blinkGap: gap...gap, reduceMotion: { reduce }, random: { roll }) { _ in
            if let pose = log.cat?.shown { log.poses.append(pose) }
        }
        log.cat = cat
        return (cat, log)
    }
    private func wait(_ seconds: Double) async throws { try await Task.sleep(for: .seconds(seconds)) }
    private func until(_ met: () -> Bool) async throws -> Bool {
        for _ in 0..<500 where !met() { try await wait(0.02) }
        return met()
    }

    @Test func blinksSmoothlyBackToRest() async throws {
        let (cat, log) = make()
        cat.update(share: 0.8)
        let whole = CatMove.blink.frames(from: CatPose(share: 0.8)).map(\.pose)
        #expect(try await until { log.poses.count >= whole.count + 1 })
        let expected: [CatPose] = [CatPose(share: 0.8)] + whole
        #expect(Array(log.poses.prefix(expected.count)) == expected)
    }

    @Test func theRandomChoiceDecides() async throws {
        let (cat, log) = make(roll: 0.1)
        cat.update(share: 0.8)
        #expect(try await until { log.poses.contains { $0.look != 0 } })
    }

    @Test func nothingMovesWithoutEyesToMove() async throws {
        for share in [nil, 0, 0.02] as [Double?] {
            let (cat, log) = make()
            cat.update(share: share)
            cat.smileBriefly()
            try await wait(0.3)
            #expect(log.poses == [CatPose(share: share)])
        }
    }

    @Test func nothingMovesWhenOffReducedOrAsleep() async throws {
        let off = make(), reduced = make(reduce: true), asleep = make()
        for (cat, _) in [off, reduced, asleep] { cat.update(share: 0.8) }
        off.0.enabled = false
        asleep.0.pause()
        for (cat, log) in [off, reduced, asleep] {
            cat.smileBriefly()
            try await wait(0.3)
            #expect(log.poses == [CatPose(share: 0.8)] && !cat.moving)
        }
    }

    @Test func interruptedMovesEndAtRest() async throws {
        let rest = CatPose(share: 0.8), later = CatPose(share: 0.45)
        let stops: [(CatAnimator) -> CatPose] = [
            { $0.enabled = false; return rest }, { $0.pause(); return rest }, { $0.update(share: 0.45); return later },
            { $0.update(share: nil); return CatPose(share: nil) }
        ]
        for stop in stops {
            let (cat, _) = make(gap: 60)
            cat.update(share: 0.8)
            cat.smileBriefly()
            #expect(try await until { cat.shown?.eyes == .happy })
            let end = stop(cat)
            #expect(try await until { !cat.moving })
            #expect(cat.shown == end)
            try await wait(0.2)
            #expect(cat.shown == end)
        }
    }

    @Test func smilesForARefreshUnlessLimitsAreLow() async throws {
        let (cat, log) = make(gap: 60)
        cat.update(share: 0.8)
        cat.smileBriefly()
        cat.smileBriefly()
        #expect(try await until { !cat.moving })
        #expect(log.poses == [CatPose(share: 0.8)] + CatMove.smile.frames(from: CatPose(share: 0.8)).map(\.pose))

        let (low, _) = make(gap: 60)
        low.update(share: 0.2)
        low.smileBriefly()
        #expect(!low.moving)
    }

    @Test func aSmileDoesNotCutACelebrationShort() async throws {
        let (cat, log) = make(gap: 60)
        cat.update(share: 0.3)
        cat.celebrate()
        try await wait(0.1)
        cat.smileBriefly()
        #expect(try await until { !cat.moving })
        #expect(log.poses.contains(CatPose(depth: 0, eyes: .happy)) && cat.shown == CatPose(share: 0.3))
    }
}
