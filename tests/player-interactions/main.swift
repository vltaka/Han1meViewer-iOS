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

var progressSave = KSPlayerProgressSavePolicy()
expect(progressSave.shouldSave(position: 1_000, now: 10), "first changed position is saved")
expect(!progressSave.shouldSave(position: 2_000, now: 14.9), "steady playback writes are throttled")
expect(progressSave.shouldSave(position: 2_000, now: 15), "latest position is saved after throttle interval")
expect(progressSave.shouldSave(position: 2_100, now: 15.1, force: true), "pause or exit flushes the latest position")
expect(!progressSave.shouldSave(position: 2_100, now: 15.2, force: true), "flushing an unchanged position does not write twice")
progressSave.reset(position: 4_000)
expect(!progressSave.shouldSave(position: 4_000, now: 20), "loaded resume position is not rewritten")
expect(progressSave.shouldSave(position: 4_100, now: 20), "new playback position is saved after reset")

let ratioInWideViewport = KSPlayerDisplayMode.ratio4x3.frame(width: 1_920, height: 1_080)
expect(abs(ratioInWideViewport.width - 1_440) < 0.001 && abs(ratioInWideViewport.height - 1_080) < 0.001,
       "fixed 4:3 frame stays inside a widescreen viewport")
let ratioInPortraitViewport = KSPlayerDisplayMode.ratio16x9.frame(width: 480, height: 640)
expect(abs(ratioInPortraitViewport.width - 480) < 0.001 && abs(ratioInPortraitViewport.height - 270) < 0.001,
       "fixed 16:9 frame stays inside a portrait viewport")
let invalidFrame = KSPlayerDisplayMode.ratio16x9.frame(width: .infinity, height: 640)
expect(invalidFrame.width == 0 && invalidFrame.height == 0, "invalid geometry is rejected safely")

let tabletViewport = KSPlayerControlViewport(width: 1_193, height: 815, isFullscreen: true, hasQuality: true, hasEpisodes: true)
let tabletLayout = tabletViewport.layout(component: 20, transport: 3, showsSkipButtons: true, lockPosition: .bottomLeft)
let componentRange = tabletLayout.componentScaleRange
expect(componentRange.upperBound > 1.5, "roomy player is not held to the old 150% component ceiling")
expect(tabletLayout.transportScale == 3, "300% transport buttons render at full size when space permits")
expect(KSPlayerControlSizing.normalized(1.2, range: componentRange) == 1.2, "valid component size is preserved")
expect(KSPlayerControlSizing.normalized(0.1, range: componentRange) == 0.75, "undersized preference is clamped")
expect(KSPlayerControlSizing.normalized(20, range: componentRange) == componentRange.upperBound, "component size stops at the measured ceiling")
expect(KSPlayerControlSizing.normalized(.nan, range: componentRange) == 1, "invalid component preference falls back to its default")
expect(KSPlayerControlSizing.normalized(.infinity, range: KSPlayerControlSizing.transportScaleRange) == 1, "invalid transport size cannot enter layout")
let wideCoverRange = KSPlayerControlSizing.episodeCoverScaleRange(width: 370, height: 800, controlScale: 1)
let narrowCoverRange = KSPlayerControlSizing.episodeCoverScaleRange(width: 270, height: 800, controlScale: 1)
expect(wideCoverRange.upperBound > 1.6, "cover size uses the free drawer width beyond the old 160% ceiling")
expect(narrowCoverRange.upperBound < wideCoverRange.upperBound, "cover ceiling decreases in a narrower drawer")
expect(wideCoverRange.upperBound * 100 + 24 + 16 + 10 + 72 <= 370, "maximum cover preserves room for row padding and readable text")
expect(KSPlayerControlSizing.normalized(.nan, range: wideCoverRange, fallback: 1.25) == 1.25, "invalid cover size uses the larger default")
let phoneViewport = KSPlayerControlViewport(width: 343, height: 193, isFullscreen: false, hasQuality: true, hasEpisodes: true)
let phoneLayout = phoneViewport.layout(component: 20, transport: 3, showsSkipButtons: true, lockPosition: .bottomLeft)
expect(phoneLayout.componentScaleRange.upperBound < tabletLayout.componentScaleRange.upperBound, "small inline player has a lower component ceiling")
expect(phoneLayout.transportScale < 3, "inline player caps rendering without changing the stored 300% preference")
expect(phoneLayout.componentScaleRange == (0.75...0.75),
       "short phone player can legitimately have one fitting size, which settings must not pass to a stepped slider")
expect(phoneLayout.componentScale == 0.75, "fixed-range phone layout still clamps the rendered component size")
let cachedPhoneViewport = KSPlayerControlViewport.decode(phoneViewport.encoded)
expect(cachedPhoneViewport == phoneViewport, "phone viewport survives storage before opening settings")
let cachedPhoneLayout = cachedPhoneViewport?.layout(component: 1, transport: 3, showsSkipButtons: true, lockPosition: .bottomLeft)
expect(cachedPhoneLayout?.componentScaleRange == phoneLayout.componentScaleRange,
       "reopening settings with cached phone geometry preserves the fixed range")
expect(componentRange.lowerBound < componentRange.upperBound,
       "roomy tablet player retains an adjustable component range")
expect(KSPlayerControlViewport.decode(tabletViewport.encoded) == tabletViewport, "settings and the player exchange the same geometry")
expect(KSPlayerControlViewport.decode("invalid") == nil, "invalid cached geometry is ignored")
let singleButtonViewport = KSPlayerControlViewport(width: 300, height: 500, isFullscreen: true, hasQuality: false, hasEpisodes: false)
let singleButtonLayout = singleButtonViewport.layout(component: 1, transport: 3, showsSkipButtons: false, lockPosition: .bottomLeft)
expect(singleButtonLayout.transportScale == 3, "hiding skip buttons frees enough width for a 300% central button")
let sideLockLayout = singleButtonViewport.layout(component: 20, transport: 3, showsSkipButtons: false, lockPosition: .centerLeft)
let sideLockCenterWidth: Double = 56.0 * sideLockLayout.transportScale
let sideLockButtonWidth: Double = max(44.0, 44.0 * sideLockLayout.componentScale)
let sideLockRequiredWidth: Double = sideLockCenterWidth + 2.0 * (sideLockButtonWidth + 8.0)
expect(sideLockRequiredWidth <= singleButtonViewport.width,
       "enlarged center button leaves room for a side lock on both sides")
let shortCoverRange = KSPlayerControlSizing.episodeCoverScaleRange(width: 370, height: 200, controlScale: 1)
expect(shortCoverRange.upperBound < wideCoverRange.upperBound, "short drawer lowers the cover ceiling to leave header and row space")
expect(tabletViewport.encoded == tabletViewport.encoded, "cached viewport encoding stays stable across rendering passes")
expect(KSPlayerControlSizing.maximumScale(upTo: 5) { $0 <= 2.3 } < 2.301,
       "space search locates the fitting boundary without a fixed percentage cap")

var videoHealth = KSPlayerVideoHealthPolicy()
videoHealth.reset(now: 0)
expect(!videoHealth.sample(now: 0, playbackTime: 0, hasNewFrame: true, monitoring: true), "first output sample starts the grace period")
expect(!videoHealth.sample(now: 7, playbackTime: 7, hasNewFrame: false, monitoring: true), "stall warning waits for sustained missing output")
expect(videoHealth.sample(now: 8, playbackTime: 8, hasNewFrame: false, monitoring: true), "advancing playback without output eventually flags suspicion")
expect(!videoHealth.sample(now: 9, playbackTime: 9, hasNewFrame: false, monitoring: true), "one stall episode is reported only once")
expect(!videoHealth.sample(now: 10, playbackTime: 10, hasNewFrame: true, monitoring: true), "new output clears the stall suspicion")
expect(!videoHealth.sample(now: 11, playbackTime: 11, hasNewFrame: false, monitoring: false), "paused or waiting playback is not diagnosed as a stall")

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

print("Player interaction and presentation policy checks passed")
