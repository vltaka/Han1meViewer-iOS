import Foundation
import KSPlayer

// Keep the real coordinator under test without pulling in the app's log store.
enum AppLogger {
    static func log(_ message: String) {}
}

@main
struct PlayerPlaybackStateTests {
    @MainActor
    static func makePlayer(autoPlay: Bool) -> (KSPlayerPlaybackStateCoordinator, KSPlayerLayer) {
        let coordinator = KSPlayerPlaybackStateCoordinator()
        let layer = KSPlayerLayer()
        coordinator.resetForMount()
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
            layer.emit(.bufferFinished)
            precondition(layer.pauseCount == 0, "Must not pause inside state.willSet")
            await flushDeferredCommands()
            precondition(layer.state == .paused && !coordinator.isPlaying)
            precondition(!layer.player.isPlaying && layer.pauseCount == 1)
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            layer.emit(.bufferFinished)
            await flushDeferredCommands()
            precondition(layer.state == .bufferFinished && coordinator.isPlaying)
            precondition(layer.player.isPlaying && layer.playCount == 1)
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            layer.emit(.bufferFinished)
            coordinator.requestPlayback(false, layer: layer)
            await flushDeferredCommands()
            precondition(layer.state == .paused && !coordinator.isPlaying)
            precondition(layer.playCount == 0, "Late startup must not undo a user's pause")
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: false)
            coordinator.requestPlayback(true, layer: layer)
            await flushDeferredCommands()
            precondition(coordinator.isPlaying && layer.player.isPlaying)
            precondition(layer.pauseCount == 0, "Manual play must override autoplay-off")
            coordinator.requestPlayback(false, layer: layer)
            precondition(!coordinator.isPlaying && !layer.player.isPlaying)
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            layer.emit(.bufferFinished)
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
            await flushDeferredCommands()
            precondition(coordinator.isPlaying && layer.player.isPlaying)
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            coordinator.requestPlayback(false, layer: nil)
            layer.emit(.bufferFinished)
            await flushDeferredCommands()
            precondition(!coordinator.isPlaying && layer.state == .paused)
            precondition(layer.playCount == 0)
        }
        do {
            let (coordinator, oldLayer) = makePlayer(autoPlay: true)
            oldLayer.emit(.bufferFinished)
            coordinator.beginMediaTransition()
            await flushDeferredCommands()
            precondition(oldLayer.playCount == 0 && !coordinator.isPlaying)
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            layer.emit(.bufferFinished)
            layer.emit(.error)
            await flushDeferredCommands()
            precondition(layer.playCount == 0 && !coordinator.isPlaying)
        }
        do {
            let (coordinator, layer) = makePlayer(autoPlay: true)
            layer.emit(.bufferFinished)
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
            coordinator.requestPlayback(shouldPlay, layer: layer)
            let player = KSVideoPlayer.Coordinator(layer: layer)
            var savedProgress: [TimeInterval] = []
            layer.onSeek = {
                coordinator.handleProgress(current: 30, total: 120, savedSeconds: 30,
                                           player: player, onProgress: { savedProgress.append($0) })
            }
            coordinator.handleProgress(current: 0, total: 120, savedSeconds: 30,
                                       player: player, onProgress: { savedProgress.append($0) })
            precondition(layer.seeks.count == 1, "A resume callback must not recursively seek")
            precondition(layer.seeks[0].time == 30 && layer.seeks[0].autoPlay == shouldPlay)
            precondition(layer.player.isPlaying == shouldPlay)
            precondition(savedProgress == [30])
        }
        print("Player playback state: 13 regression scenarios passed")
    }
}
