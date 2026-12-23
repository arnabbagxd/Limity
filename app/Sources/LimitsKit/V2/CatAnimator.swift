import AppKit

/// Moves the menu bar cat. Nothing runs between blinks except one sleeping timer.
@MainActor final class CatAnimator {
    var enabled = true { didSet { if enabled != oldValue { settle() } } }

    private let onFrame: (NSImage) -> Void
    private let reduceMotion: () -> Bool
    private let blinkGap: ClosedRange<Double>
    private var share: Double?
    /// The last real reading, so a gap in readings doesn't hide a reset
    private var known: Double?
    private var shown: CatPose?
    private var paused = false
    private var move: Task<Void, Never>?
    private var blink: Timer?

    convenience init(onFrame: @escaping (NSImage) -> Void) {
        self.init(blinkGap: 6...12, reduceMotion: { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }, onFrame: onFrame)
    }

    init(blinkGap: ClosedRange<Double>, reduceMotion: @escaping () -> Bool, onFrame: @escaping (NSImage) -> Void) {
        (self.blinkGap, self.reduceMotion, self.onFrame) = (blinkGap, reduceMotion, onFrame)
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
        scheduleBlink()
    }

    private func show(_ pose: CatPose) {
        guard pose != shown else { return }
        shown = pose
        onFrame(Cat.image(pose))
    }

    private func run(_ steps: @escaping @MainActor (CatAnimator) async -> Void) {
        move?.cancel()
        blink?.invalidate()
        move = Task { [weak self] in
            guard let self, !Task.isCancelled else { return }
            await steps(self)
            guard !Task.isCancelled else { return }
            move = nil
            scheduleBlink()
        }
    }

    private func glide(to end: CatPose) async {
        let from = shown?.depth ?? end.depth, clock = ContinuousClock(), start = clock.now
        while true {
            let t = min((clock.now - start) / .seconds(0.4), 1)
            let eased = t * t * (3 - 2 * t)
            show(CatPose(depth: from + (end.depth - from) * eased, eyes: end.eyes))
            guard t < 1, from != end.depth else { return }
            try? await Task.sleep(for: .milliseconds(33))
            guard !Task.isCancelled else { return }
        }
    }

    private func scheduleBlink() {
        blink?.invalidate()
        blink = nil
        // With no reading the eyes are already closed.
        guard animates, share != nil else { return }
        let timer = Timer(timeInterval: .random(in: blinkGap), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.closeEyes() }
        }
        timer.tolerance = min(1, timer.timeInterval / 10)
        RunLoop.main.add(timer, forMode: .common)
        blink = timer
    }

    private func closeEyes() {
        guard animates, share != nil else { return }
        run {
            let open = CatPose(share: $0.share)
            $0.show(CatPose(depth: open.depth, eyes: .closed))
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            $0.show(open)
        }
    }

    isolated deinit {
        move?.cancel()
        blink?.invalidate()
    }
}
