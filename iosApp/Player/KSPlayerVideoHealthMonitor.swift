import AVFoundation
import Combine
import KSPlayer
import QuartzCore

/// Low-rate supplemental output sampling. Missing output is only a suspicion:
/// it does not prove an AVPlayerLayer display failure and cannot trigger a seek.
@MainActor
final class KSPlayerVideoHealthMonitor: ObservableObject {
    @Published private(set) var suspectsStall = false
    private weak var item: AVPlayerItem?
    private var output: AVPlayerItemVideoOutput?
    private var policy = KSPlayerVideoHealthPolicy()
    private var lastReattachAt = -Double.infinity

    func resetGracePeriod() {
        policy.reset(now: ProcessInfo.processInfo.systemUptime)
        suspectsStall = false
    }

    func stop() {
        if let item, let output { item.remove(output) }
        item = nil
        output = nil
        resetGracePeriod()
    }

    func sample(player: MediaPlayerProtocol?, isPlaying: Bool, isWaiting: Bool) {
        guard let av = player as? KSAVPlayer,
              !av.isExternalPlaybackActive,
              av.pipController?.isPictureInPictureActive != true,
              let currentItem = av.player.currentItem else {
            stop()
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if item !== currentItem {
            stop()
            let newOutput = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
            // An auxiliary output must never suppress the normal AVPlayerLayer.
            newOutput.suppressesPlayerRendering = false
            currentItem.add(newOutput)
            item = currentItem
            output = newOutput
        }
        let shouldMonitor = isPlaying && !isWaiting && av.player.timeControlStatus == .playing
        let clock = av.player.currentTime()
        var hasNewFrame = false
        if shouldMonitor, let output, clock.isNumeric, output.hasNewPixelBuffer(forItemTime: clock) {
            var frameTime = CMTime.invalid
            hasNewFrame = output.copyPixelBuffer(forItemTime: clock, itemTimeForDisplay: &frameTime) != nil
        }
        if hasNewFrame, suspectsStall { suspectsStall = false }
        if !shouldMonitor { suspectsStall = false }

        // Repair only a demonstrably detached layer, without disturbing the
        // playback clock, pause intent, rate, item, or ordinary buffering.
        if shouldMonitor, av.view?.window != nil, av.playerLayer.player !== av.player,
           now - lastReattachAt > 10 {
            reattach(av, reason: "detached-layer")
        }
        if policy.sample(now: now, playbackTime: clock.seconds, hasNewFrame: hasNewFrame, monitoring: shouldMonitor) {
            suspectsStall = true
            let access = currentItem.accessLog()?.events.last
            let error = currentItem.errorLog()?.events.last
            AppLogger.log(
                "player video-output-stall suspected=true time=\(clock.seconds) " +
                "attached=\(av.playerLayer.player === av.player) ready=\(av.playerLayer.isReadyForDisplay) " +
                "inWindow=\(av.view?.window != nil) " +
                "dropped=\(access?.numberOfDroppedVideoFrames ?? -1) stalls=\(access?.numberOfStalls ?? -1) " +
                "errorCode=\(error?.errorStatusCode ?? 0)"
            )
        }
    }

    func recoverDisplay(player: MediaPlayerProtocol?) {
        guard let av = player as? KSAVPlayer,
              !av.isExternalPlaybackActive,
              av.pipController?.isPictureInPictureActive != true else { return }
        reattach(av, reason: "user-request")
    }

    private func reattach(_ av: KSAVPlayer, reason: String) {
        lastReattachAt = ProcessInfo.processInfo.systemUptime
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        av.playerLayer.player = nil
        av.playerLayer.player = av.player
        CATransaction.commit()
        resetGracePeriod()
        AppLogger.log("player renderer reattach reason=\(reason) time=\(av.player.currentTime().seconds)")
    }
}
