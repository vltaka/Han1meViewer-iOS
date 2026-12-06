import Foundation
import KSPlayer

// Keep the real coordinator under test without pulling in the app's log store.
enum AppLogger {
    // Exercise playback with diagnostic early returns enabled.
    static let isEnabled = false
    static func log(_ message: @autoclosure () -> String) {}
}

@main
struct PlayerPlaybackStateTests {
    @MainActor
    static func makePlayer(autoPlay: Bool) -> (KSPlayerPlaybackStateCoordinator, KSPlayerLayer) {
        let coordinator = KSPlayerPlaybackStateCoordinator()
        let layer = KSPlayerLayer()
        coordinator.resetForMount()
        coordinator.setInitialPlaybackIntent(autoPlay)
        layer.onState = { [weak coordinator, weak layer] state in
            guard let coordinator, let layer else { return }
            coordinator.handleState(
                layer: layer, state: state,
                url: URL(fileURLWithPath: "/test-video.mp4"),
                autoPlay: autoPlay, onNaturalSize: { _ in }
            )
        }
        return (coordinator, layer)
    }

    static func flushDeferredCommands() async {
        // Yield the main actor so the startup command exits KSPlayer's willSet.
        try? await Task.sleep(nanoseconds: 10_000_000)
    }

    @MainActor
    static func main() async {
        do {
            let (coordinator, layer) = makePlayer(autoPlay: false)
            layer.emit(.readyToPlay)
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 0,
                                       player: KSVideoPlayer.Coordinator(layer: layer), onProgress: { _ in })
            precondition(layer.pauseCount == 0, "Must not pause inside state.willSet")
            await flushDeferredCommands()
            precondition(layer.state == .paused && !coordinator.isPlaying)
            precondition(!layer.player.isPlaying && layer.pauseCount == 1)
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            layer.emit(.readyToPlay)
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 0,
                                       player: KSVideoPlayer.Coordinator(layer: layer), onProgress: { _ in })
            await flushDeferredCommands()
            precondition(layer.state == .bufferFinished && coordinator.isPlaying)
            precondition(layer.player.isPlaying && layer.playCount == 1)
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            layer.emit(.readyToPlay)
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 0,
                                       player: KSVideoPlayer.Coordinator(layer: layer), onProgress: { _ in })
            coordinator.requestPlayback(false, layer: layer)
            await flushDeferredCommands()
            precondition(layer.state == .paused && !coordinator.isPlaying)
            precondition(layer.playCount == 0, "Late startup must not undo a user's pause")
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: false)
            coordinator.requestPlayback(true, layer: layer)
            layer.emit(.readyToPlay)
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 0,
                                       player: KSVideoPlayer.Coordinator(layer: layer), onProgress: { _ in })
            await flushDeferredCommands()
            precondition(coordinator.isPlaying && layer.player.isPlaying)
            precondition(layer.pauseCount == 0, "Manual play must override autoplay-off")
            coordinator.requestPlayback(false, layer: layer)
            precondition(!coordinator.isPlaying && !layer.player.isPlaying)
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            layer.emit(.readyToPlay)
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 0,
                                       player: KSVideoPlayer.Coordinator(layer: layer), onProgress: { _ in })
            for _ in 0..<20 {
                coordinator.requestPlayback(!coordinator.isPlaying, layer: layer)
            }
            coordinator.requestPlayback(false, layer: layer)
            await flushDeferredCommands()
            precondition(!coordinator.isPlaying && layer.state == .paused)
            precondition(!layer.player.isPlaying, "The last tap must win")
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: false)
            coordinator.requestPlayback(true, layer: nil)
            layer.emit(.readyToPlay)
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 0,
                                       player: KSVideoPlayer.Coordinator(layer: layer), onProgress: { _ in })
            await flushDeferredCommands()
            precondition(coordinator.isPlaying && layer.player.isPlaying)
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            coordinator.requestPlayback(false, layer: nil)
            layer.emit(.readyToPlay)
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 0,
                                       player: KSVideoPlayer.Coordinator(layer: layer), onProgress: { _ in })
            await flushDeferredCommands()
            precondition(!coordinator.isPlaying && layer.state == .paused)
            precondition(layer.playCount == 0)
        }
        do {
            let (coordinator, oldLayer) = makePlayer(autoPlay: true)
            oldLayer.emit(.readyToPlay)
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 0,
                                       player: KSVideoPlayer.Coordinator(layer: oldLayer), onProgress: { _ in })
            coordinator.beginMediaTransition()
            await flushDeferredCommands()
            precondition(oldLayer.playCount == 0 && !coordinator.isPlaying)
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            layer.emit(.readyToPlay)
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 0,
                                       player: KSVideoPlayer.Coordinator(layer: layer), onProgress: { _ in })
            layer.emit(.error)
            await flushDeferredCommands()
            precondition(layer.playCount == 0 && !coordinator.isPlaying)
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            layer.emit(.readyToPlay)
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 0,
                                       player: KSVideoPlayer.Coordinator(layer: layer), onProgress: { _ in })
            coordinator.cancelPendingPlayback()
            await flushDeferredCommands()
            precondition(layer.playCount == 0, "An unmounted player must not restart")
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: false)
            coordinator.requestPlayback(true, layer: nil)
            layer.emit(.error)
            precondition(!coordinator.isPlaying, "A failure must clear queued play intent")
            layer.emit(.readyToPlay)
            await flushDeferredCommands()
            precondition(layer.playCount == 0)
        }
        for shouldPlay in [false, true] {
            let (coordinator, layer) = makePlayer(autoPlay: shouldPlay)
            layer.emit(.readyToPlay)
            coordinator.requestPlayback(shouldPlay, layer: layer)
            let player = KSVideoPlayer.Coordinator(layer: layer)
            var savedProgress: [TimeInterval] = []
            layer.onSeek = {
                coordinator.handleProgress(current: 30, total: 120, savedSeconds: 30,
                                           player: player, onProgress: { savedProgress.append($0) })
            }
            coordinator.handleProgress(current: 0, total: 120, savedSeconds: 30,
                                       player: player, onProgress: { savedProgress.append($0) })
            await flushDeferredCommands()
            precondition(layer.seeks.count == 1, "A resume callback must not recursively seek")
            precondition(layer.seeks[0].time == 30 && !layer.seeks[0].autoPlay)
            precondition(layer.player.isPlaying == shouldPlay)
            precondition(savedProgress == [30])
            coordinator.handleProgress(current: 31, total: 120, savedSeconds: 30,
                                      player: player, onProgress: { savedProgress.append($0) })
            coordinator.handleProgress(current: 20, total: 120, savedSeconds: 30,
                                      player: player, onProgress: { savedProgress.append($0) })
            precondition(savedProgress == [30, 31, 20], "Once restored, subsequent progress must not be re-locked")
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            let withoutLayer = KSVideoPlayer.Coordinator()
            var savedProgress: [TimeInterval] = []
            coordinator.handleProgress(current: 0, total: 120, savedSeconds: 42,
                                       player: withoutLayer, onProgress: { savedProgress.append($0) })
            precondition(savedProgress.isEmpty && layer.seeks.isEmpty, "Do not persist initial zero before resume seek")
            let attached = KSVideoPlayer.Coordinator(layer: layer)
            coordinator.handleProgress(current: 0, total: 120, savedSeconds: 7,
                                       player: attached, onProgress: { savedProgress.append($0) })
            precondition(layer.seeks.count == 1 && layer.seeks[0].time == 42, "Resume target must remain stable")
            coordinator.handleProgress(current: 4, total: 120, savedSeconds: 7,
                                       player: attached, onProgress: { savedProgress.append($0) })
            precondition(savedProgress.isEmpty, "Progress before the seek landing must not overwrite the saved position")
            coordinator.handleProgress(current: 42, total: 120, savedSeconds: 7,
                                       player: attached, onProgress: { savedProgress.append($0) })
            precondition(savedProgress == [42])
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            let player = KSVideoPlayer.Coordinator(layer: layer)
            var savedProgress: [TimeInterval] = []
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 25,
                                       player: player, onProgress: { savedProgress.append($0) })
            coordinator.cancelResumeSeekForUserAction()
            coordinator.handleProgress(current: 5, total: 100, savedSeconds: 25,
                                       player: player, onProgress: { savedProgress.append($0) })
            precondition(layer.seeks.count == 1, "A manual seek cancels any later resume seek")
            precondition(savedProgress == [5])
            coordinator.handleProgress(current: 4, total: 100, savedSeconds: 25,
                                       player: player, onProgress: { savedProgress.append($0) })
            precondition(savedProgress == [5, 4], "A later manual rewind must continue to update progress")
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            layer.seekCompletionResult = false
            let player = KSVideoPlayer.Coordinator(layer: layer)
            var savedProgress: [TimeInterval] = []
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 25,
                                       player: player, onProgress: { savedProgress.append($0) })
            coordinator.cancelResumeSeekForUserAction()
            await flushDeferredCommands()
            coordinator.handleProgress(current: 5, total: 100, savedSeconds: 25,
                                       player: player, onProgress: { savedProgress.append($0) })
            coordinator.handleProgress(current: 4, total: 100, savedSeconds: 25,
                                       player: player, onProgress: { savedProgress.append($0) })
            precondition(layer.seeks.count == 1 && savedProgress == [5, 4], "A canceled seek callback must not restart recovery")
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            layer.seekCompletionResult = false
            let player = KSVideoPlayer.Coordinator(layer: layer)
            let save: (TimeInterval) -> Void = { _ in }
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 25, player: player, onProgress: save)
            await flushDeferredCommands()
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 25, player: player, onProgress: save)
            await flushDeferredCommands()
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 25, player: player, onProgress: save)
            precondition(layer.seeks.count == 2, "Failed resume seeks must stop after two attempts")
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: false)
            coordinator.requestPlayback(false, layer: layer)
            let player = KSVideoPlayer.Coordinator(layer: layer)
            var savedProgress: [TimeInterval] = []
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 25,
                                       player: player, onProgress: { savedProgress.append($0) })
            await flushDeferredCommands()
            precondition(layer.seeks.count == 1 && !layer.player.isPlaying)
            precondition(savedProgress == [25], "A completed resume seek must settle even when playback remains paused")
            coordinator.handleProgress(current: 26, total: 100, savedSeconds: 25,
                                       player: player, onProgress: { savedProgress.append($0) })
            precondition(savedProgress == [25, 26])
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            coordinator.setLifecyclePlaybackAllowed(false)
            layer.emit(.readyToPlay)
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 0,
                                       player: KSVideoPlayer.Coordinator(layer: layer), onProgress: { _ in })
            await flushDeferredCommands()
            precondition(layer.playCount == 0 && !layer.player.isPlaying)
            precondition(coordinator.playbackIntentForLifecycle)
            coordinator.setLifecyclePlaybackAllowed(true)
            coordinator.requestPlayback(true, layer: layer)
            precondition(layer.player.isPlaying, "Foreground restoration must release the queued play intent")
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            coordinator.setLifecyclePlaybackAllowed(false)
            layer.play()
            await flushDeferredCommands()
            precondition(!layer.player.isPlaying, "A background audio-interruption resume must be suppressed")
            coordinator.setLifecyclePlaybackAllowed(true)
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            layer.defersSeekCompletions = true
            let player = KSVideoPlayer.Coordinator(layer: layer)
            var savedProgress: [TimeInterval] = []
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 25,
                                       player: player, onProgress: { savedProgress.append($0) })
            precondition(layer.pendingSeekCompletionCount == 1)
            coordinator.beginMediaTransition()
            layer.completeNextSeek()
            await flushDeferredCommands()
            precondition(layer.playCount == 0 && savedProgress.isEmpty,
                         "A completion from an unloaded source must be ignored")
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            layer.defersSeekCompletions = true
            let player = KSVideoPlayer.Coordinator(layer: layer)
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 25, player: player, onProgress: { _ in })
            coordinator.setLifecyclePlaybackAllowed(false)
            coordinator.requestPlayback(false, layer: layer)
            layer.completeNextSeek()
            await flushDeferredCommands()
            precondition(!layer.player.isPlaying, "A late resume seek must not start playback in background")
            coordinator.setLifecyclePlaybackAllowed(true)
            coordinator.requestPlayback(true, layer: layer)
            precondition(layer.player.isPlaying)
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            layer.emit(.readyToPlay)
            coordinator.handleProgress(current: 0, total: 0, savedSeconds: 35,
                                       player: KSVideoPlayer.Coordinator(layer: layer), onProgress: { _ in })
            await flushDeferredCommands()
            precondition(layer.seeks.count == 1 && layer.seeks[0].time == 35)
            precondition(layer.player.isPlaying, "Unknown duration must not prevent saved-position startup")
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 0,
                                       player: KSVideoPlayer.Coordinator(layer: layer), onProgress: { _ in })
            coordinator.setLifecyclePlaybackAllowed(false)
            precondition(coordinator.playbackIntentForLifecycle, "Canceling deferred startup must retain intent")
            await flushDeferredCommands()
            precondition(layer.playCount == 0)
        }
        for shouldPlay in [false, true] {
            let (coordinator, layer) = makePlayer(autoPlay: shouldPlay)
            layer.defersSeekCompletions = true
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 25,
                                       player: KSVideoPlayer.Coordinator(layer: layer), onProgress: { _ in })
            coordinator.cancelResumeSeekForUserAction()
            coordinator.completeUserSeek(layer: layer)
            layer.completeNextSeek(result: false)
            await flushDeferredCommands()
            precondition(layer.player.isPlaying == shouldPlay, "Manual seeking must retain playback intent")
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            coordinator.handleProgress(current: 0, total: 100, savedSeconds: 0,
                                       player: KSVideoPlayer.Coordinator(layer: layer), onProgress: { _ in })
            await flushDeferredCommands()
            coordinator.requestPlayback(false, layer: layer)
            layer.play()
            await flushDeferredCommands()
            precondition(!layer.player.isPlaying, "An interruption resume must respect manual pause")
        }
        print("Player playback state regression scenarios passed")
    }
}
