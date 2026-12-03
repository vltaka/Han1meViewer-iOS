import Foundation

/// Pure state helpers for player interactions; kept Foundation-only so CI can
/// exercise gesture and seek behavior without UIKit or KSPlayer.
struct KSPlayerPendingSeek: Equatable {
    private(set) var target: TimeInterval?
    private(set) var generation: UInt64 = 0
    private var matchingProgressCount = 0

    mutating func begin(_ target: TimeInterval) {
        generation &+= 1
        self.target = target.isFinite ? max(0, target) : nil
        matchingProgressCount = 0
    }

    /// Reject stale playback times until the requested position is observed
    /// twice in succession. A single near-target sample can arrive while the
    /// player is still settling from the previous position.
    mutating func shouldIgnoreProgress(
        _ current: TimeInterval,
        tolerance: TimeInterval = 1.5,
        requiredConfirmations: Int = 2
    ) -> Bool {
        guard let target else { return false }
        guard current.isFinite else {
            matchingProgressCount = 0
            return true
        }
        if abs(current - target) <= max(0, tolerance) {
            matchingProgressCount += 1
            guard matchingProgressCount >= max(1, requiredConfirmations) else { return true }
            self.target = nil
            matchingProgressCount = 0
            return false
        }
        matchingProgressCount = 0
        return true
    }

    mutating func clear() {
        target = nil
        matchingProgressCount = 0
        generation &+= 1
    }
}

struct KSPlayerVolumeStepNormalizer: Equatable {
    static let defaultStep: Float = 0.05
    private(set) var stableValue: Float?
    private(set) var pendingWriteTargets: [Float] = []

    mutating func reset(to value: Float) {
        stableValue = Self.clamp(value)
        pendingWriteTargets.removeAll()
    }

    /// Normalizes an observed system-volume change to a single fixed step in
    /// the same direction. Pending write echoes are consumed in order so a
    /// delayed earlier echo cannot reverse a later target.
    mutating func process(observed rawValue: Float, step rawStep: Float = defaultStep) -> (target: Float, shouldWrite: Bool) {
        guard rawValue.isFinite else { return (stableValue ?? 0, false) }
        let observed = Self.clamp(rawValue)
        let step = rawStep.isFinite ? max(0, min(rawStep, 1)) : Self.defaultStep
        guard let stableValue else {
            reset(to: observed)
            return (observed, false)
        }

        if let echoIndex = pendingWriteTargets.firstIndex(where: { abs(observed - $0) <= 0.018 }) {
            pendingWriteTargets.removeFirst(echoIndex + 1)
            if let newestTarget = pendingWriteTargets.last {
                self.stableValue = newestTarget
                return (newestTarget, abs(observed - newestTarget) > 0.018)
            }
            self.stableValue = observed
            return (observed, false)
        }

        let delta = observed - stableValue
        guard abs(delta) > 0.001 else {
            return (stableValue, false)
        }

        let target = Self.clamp(stableValue + (delta > 0 ? step : -step))
        self.stableValue = target
        let shouldWrite = abs(target - observed) > 0.018
        if shouldWrite {
            pendingWriteTargets.append(target)
            if pendingWriteTargets.count > 8 { pendingWriteTargets.removeFirst(pendingWriteTargets.count - 8) }
        }
        return (target, shouldWrite)
    }

    private static func clamp(_ value: Float) -> Float {
        guard value.isFinite else { return 0 }
        return max(0, min(1, value))
    }
}

enum KSPlayerGestureDecision: Equatable {
    case undecided
    case horizontalSeek
    case verticalAdjustment
}

enum KSPlayerGestureClassifier {
    static func decision(translationX: CGFloat, translationY: CGFloat, tapSlop: CGFloat = 8, gestureSlop: CGFloat = 12) -> KSPlayerGestureDecision {
        let dx = translationX.isFinite ? translationX : 0
        let dy = translationY.isFinite ? translationY : 0
        let distance = hypot(dx, dy)
        if distance <= max(0, tapSlop) { return .undecided }
        guard distance >= max(tapSlop, gestureSlop) else { return .undecided }
        return abs(dx) > abs(dy) ? .horizontalSeek : .verticalAdjustment
    }
}
