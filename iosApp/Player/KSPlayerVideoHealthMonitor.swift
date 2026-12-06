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
    private weak var diagnosticPlayer: AVPlayer?
    private var policy = KSPlayerVideoHealthPolicy()
    private var lastReattachAt = -Double.infinity

    func resetGracePeriod() {
        policy.reset(now: ProcessInfo.processInfo.systemUptime)
        suspectsStall = false
    }

    func stop(reason: String = "stop") {
        if let item, let output {
            let outputID = KSPlayerPlaybackDiagnostics.objectID(output)
            AppLogger.log("player output event=rm-pre oid=\(outputID) why=\(reason) \(KSPlayerPlaybackDiagnostics.clock(diagnosticPlayer, item: item))")
            item.remove(output)
            AppLogger.log("player output event=rm-post oid=\(outputID) why=\(reason) \(KSPlayerPlaybackDiagnostics.clock(diagnosticPlayer, item: item))")
        }
        item = nil
        output = nil
        diagnosticPlayer = nil
        resetGracePeriod()
    }

    func sample(player: MediaPlayerProtocol?, isPlaying: Bool, isWaiting: Bool) {
        guard let av = player as? KSAVPlayer,
              !av.isExternalPlaybackActive,
              av.pipController?.isPictureInPictureActive != true,
              let currentItem = av.player.currentItem else {
            stop(reason: "no-item")
            return
        }
        let shouldMonitor = isPlaying && !isWaiting && av.player.timeControlStatus == .playing
        guard shouldMonitor else {
            stop(reason: "idle")
            return
        }
        let now = ProcessInfo.processInfo.systemUptime
        if item !== currentItem {
            stop(reason: "new-item")
            let newOutput = AVPlayerItemVideoOutput(pixelBufferAttributes: nil)
            // An auxiliary output must never suppress the normal AVPlayerLayer.
            newOutput.suppressesPlayerRendering = false
            let outputID = KSPlayerPlaybackDiagnostics.objectID(newOutput)
            AppLogger.log("player output event=add-pre oid=\(outputID) \(KSPlayerPlaybackDiagnostics.snapshot(player))")
            currentItem.add(newOutput)
            AppLogger.log("player output event=add-post oid=\(outputID) \(KSPlayerPlaybackDiagnostics.snapshot(player))")
            item = currentItem
            output = newOutput
            diagnosticPlayer = av.player
        }
        let clock = av.player.currentTime()
        var hasNewFrame = false
        var frameTime = CMTime.invalid
        if let output, clock.isNumeric, output.hasNewPixelBuffer(forItemTime: clock) {
            hasNewFrame = output.copyPixelBuffer(forItemTime: clock, itemTimeForDisplay: &frameTime) != nil
        }
        AppLogger.log(
            "player output event=frame oid=\(KSPlayerPlaybackDiagnostics.objectID(output)) " +
            "copied=\(hasNewFrame) framet=\(frameTime.seconds) sample=\(clock.seconds) " +
            KSPlayerPlaybackDiagnostics.snapshot(player)
        )
        if hasNewFrame, suspectsStall { suspectsStall = false }

        // Repair only a demonstrably detached layer, without disturbing the
        // playback clock, pause intent, rate, item, or ordinary buffering.
        if av.view?.window != nil, av.playerLayer.player !== av.player,
           now - lastReattachAt > 10 {
            reattach(av, reason: "detached-layer")
        }
        if policy.sample(now: now, playbackTime: clock.seconds, hasNewFrame: hasNewFrame, monitoring: true) {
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
        AppLogger.log("player output event=link-pre why=\(reason) \(KSPlayerPlaybackDiagnostics.snapshot(av))")
        lastReattachAt = ProcessInfo.processInfo.systemUptime
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        av.playerLayer.player = nil
        av.playerLayer.player = av.player
        CATransaction.commit()
        resetGracePeriod()
        AppLogger.log("player renderer reattach reason=\(reason) time=\(av.player.currentTime().seconds) \(KSPlayerPlaybackDiagnostics.snapshot(av))")
    }
}
