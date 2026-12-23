import AppKit

/// Moves the menu bar cat. Nothing runs between movements except one sleeping timer.
@MainActor final class CatAnimator {
    var enabled = true { didSet { if enabled != oldValue { settle() } } }

    private let onFrame: (NSImage) -> Void
    private let reduceMotion: () -> Bool
    private let blinkGap: ClosedRange<Double>
    /// A number from 0 up to 1. Decides how long to wait and what to do.
    private let random: () -> Double
    private var habits = CatHabits()
    private var share: Double?
    /// The last real reading, so a gap in readings doesn't hide a reset
    private var known: Double?
    private(set) var shown: CatPose?
    private var paused = false
    private var move: Task<Void, Never>?
    /// The current movement is a small one that anything else may interrupt.
    private var fidgeting = false
    private var next: Timer?

    convenience init(onFrame: @escaping (NSImage) -> Void) {
        self.init(blinkGap: 6...12, reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }, onFrame: onFrame)
    }

    init(blinkGap: ClosedRange<Double>, reduceMotion: @escaping () -> Bool,
         random: @escaping () -> Double = { .random(in: 0..<1) }, onFrame: @escaping (NSImage) -> Void) {
        (self.blinkGap, self.reduceMotion, self.random, self.onFrame) = (blinkGap, reduceMotion, random, onFrame)
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(pause), name: NSWorkspace.screensDidSleepNotification, object: nil)
        center.addObserver(self, selector: #selector(resume), name: NSWorkspace.screensDidWakeNotification, object: nil)
        center.addObserver(self, selector: #selector(settle),
                           name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
    }

    var moving: Bool { move != nil }
    private var animates: Bool { enabled && !paused && !reduceMotion() }

    func update(share new: Double?) {
        guard shown == nil || new != share else { return }
        let reset = if let new, let known { new - known > 0.3 } else { false }
        share = new
        if let new { known = new }
        guard animates, shown != nil else { return settle() }
        if reset { celebrate() } else { run { await $0.glide(to: CatPose(share: new)) } }
    }

    /// Pops right up with a happy face, then goes to where the share puts it.
    func celebrate() {
        guard animates else { return }
        run {
            await $0.glide(to: CatPose(depth: 0, eyes: .happy))
            try? await Task.sleep(for: .seconds(1.4))
            guard !Task.isCancelled else { return }
            await $0.glide(to: CatPose(share: $0.share))
        }
    }

    /// A short happy face, for when the person asks for a refresh. Skipped when limits are low, unknown or used up.
    func smileBriefly() {
        guard animates, !moving || fidgeting, let share, (share * 100).rounded() > 20 else { return }
        play(.smile)
    }

    @objc func pause() {
        guard !paused else { return }
        paused = true
        settle()
    }

    @objc func resume() {
        guard paused else { return }
        paused = false
        settle()
    }

    /// Stops any movement and shows the plain pose for the current share.
    @objc private func settle() {
        move?.cancel()
        move = nil
        show(CatPose(share: share))
        scheduleNext()
    }

    private func show(_ pose: CatPose) {
        guard pose != shown else { return }
        shown = pose
        onFrame(Cat.image(pose))
    }

    private func run(_ steps: @escaping @MainActor (CatAnimator) async -> Void) {
        move?.cancel()
        next?.invalidate()
        fidgeting = false
        move = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            await steps(self)
            guard !Task.isCancelled else { return }
            move = nil
            scheduleNext()
        }
    }

    private func glide(to end: CatPose) async {
        let from = shown ?? end, still = from.moved(to: end, by: 0) == end, clock = ContinuousClock(), start = clock.now
        while true {
            let t = min((clock.now - start) / .seconds(0.4), 1)
            show(from.moved(to: end, by: t))
            guard t < 1, !still else { return }
            try? await Task.sleep(for: .milliseconds(33))
            guard !Task.isCancelled else { return }
        }
    }

    private func scheduleNext() {
        next?.invalidate()
        next = nil
        // With no reading the eyes stay closed, and when used up only the ears show.
        guard animates, share != nil, !CatPose(share: share).hidesEyes else { return }
        let wait = blinkGap.lowerBound + (blinkGap.upperBound - blinkGap.lowerBound) * random()
        let timer = Timer(timeInterval: wait, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.fidget() }
        }
        timer.tolerance = min(1, timer.timeInterval / 10)
        RunLoop.main.add(timer, forMode: .common)
        next = timer
    }

    private func fidget() {
        guard animates, let share else { return }
        play(habits.next(share: share, roll: random))
    }

    private func play(_ move: CatMove) {
        run {
            for frame in move.frames(from: CatPose(share: $0.share)) {
                $0.show(frame.pose)
                try? await Task.sleep(for: .seconds(frame.seconds))
                guard !Task.isCancelled else { return }
            }
        }
        fidgeting = move != .smile
    }

    isolated deinit {
        move?.cancel()
        next?.invalidate()
    }
}
