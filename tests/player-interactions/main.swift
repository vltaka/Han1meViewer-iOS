import Foundation

private func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    guard condition() else {
        fatalError("FAIL: \(message)")
    }
}

private func near(_ lhs: Float, _ rhs: Float, tolerance: Float = 0.0001) -> Bool {
    abs(lhs - rhs) <= tolerance
}

var seek = KSPlayerPendingSeek()
seek.begin(30)
expect(seek.shouldIgnoreProgress(8), "ignore old progress while seek starts")
expect(seek.shouldIgnoreProgress(29.5), "one near-target sample is not enough to release seek protection")
expect(seek.target == 30, "pending target survives first confirmation")
expect(seek.shouldIgnoreProgress(8), "ignore stale progress after one near-target sample")
expect(seek.shouldIgnoreProgress(29.5), "near-target confirmation must be consecutive")
expect(!seek.shouldIgnoreProgress(30.2), "release seek protection after two consecutive confirmations")
expect(seek.target == nil, "confirmed target is cleared")
expect(!seek.shouldIgnoreProgress(8), "ordinary progress resumes after confirmation")

seek.begin(45)
let firstGeneration = seek.generation
seek.begin(60)
expect(seek.generation == firstGeneration + 1, "new seek has its own generation")
expect(seek.target == 60, "new seek replaces the previous target")
seek.clear()
expect(seek.target == nil, "cancel clears the pending seek")
seek.begin(.nan)
expect(seek.target == nil, "non-finite seek target is rejected")

var volume = KSPlayerVolumeStepNormalizer()
volume.reset(to: 0.20)
let firstStep = volume.process(observed: 0.30)
expect(near(firstStep.target, 0.25) && firstStep.shouldWrite, "large increase is normalized to one +5% step")
let secondStep = volume.process(observed: 0.40)
expect(near(secondStep.target, 0.30) && secondStep.shouldWrite, "rapid increase queues the next +5% step")
let delayedEcho = volume.process(observed: 0.25)
expect(near(delayedEcho.target, 0.30) && delayedEcho.shouldWrite, "older write echo cannot reverse the newest target")
let currentEcho = volume.process(observed: 0.30)
expect(near(currentEcho.target, 0.30) && !currentEcho.shouldWrite, "latest write echo is consumed without another step")
expect(near(volume.stableValue ?? -1, 0.30), "stable volume follows the latest normalized target")
let invalidVolume = volume.process(observed: .nan)
expect(near(invalidVolume.target, 0.30) && !invalidVolume.shouldWrite, "non-finite volume sample is ignored")

volume.reset(to: 0.98)
let upperBound = volume.process(observed: 1)
expect(near(upperBound.target, 1) && !upperBound.shouldWrite, "volume step clamps at one")
volume.reset(to: 0.02)
let lowerBound = volume.process(observed: 0)
expect(near(lowerBound.target, 0) && !lowerBound.shouldWrite, "volume step clamps at zero")

expect(KSPlayerGestureClassifier.decision(translationX: 0, translationY: 0) == .undecided, "touch start stays undecided")
expect(KSPlayerGestureClassifier.decision(translationX: 10, translationY: 0) == .undecided, "movement below gesture slop does not classify")
expect(KSPlayerGestureClassifier.decision(translationX: 20, translationY: 2) == .horizontalSeek, "horizontal movement classifies as seek")
expect(KSPlayerGestureClassifier.decision(translationX: 2, translationY: -20) == .verticalAdjustment, "vertical movement classifies as adjustment")
expect(KSPlayerGestureClassifier.decision(translationX: .nan, translationY: .nan) == .undecided, "non-finite gesture values are safe")

print("Player interaction state checks passed")
