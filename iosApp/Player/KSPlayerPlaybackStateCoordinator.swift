import Combine
import Foundation
import KSPlayer

/// Owns startup/resume guards and translates KSPlayer callbacks into stable
/// UI state. Keeping these flags together prevents a view rebuild from
/// accidentally bypassing one half of the resume-protection sequence.
@MainActor
final class KSPlayerPlaybackStateCoordinator: ObservableObject {
    @Published private(set) var isPlaying = false

    private var hasReachedStartPlayTime = false
    private var hasAppliedResumeSeek = false
    private var naturalSizeReported = false
    private var autoPlayApplied = false
    private var pendingPlaybackRequest: Bool?
    private var initialPlaybackTask: Task<Void, Never>?
    private var stateLogBudget = 0

    func resetForMount() {
        cancelPendingPlayback()
        autoPlayApplied = false
        stateLogBudget = 8
    }

    func beginMediaTransition() {
        cancelPendingPlayback()
        hasReachedStartPlayTime = false
        hasAppliedResumeSeek = false
        naturalSizeReported = false
        autoPlayApplied = false
        isPlaying = false
        stateLogBudget = 8
    }

    func cancelPendingPlayback() {
        initialPlaybackTask?.cancel()
        initialPlaybackTask = nil
        pendingPlaybackRequest = nil
    }

    /// A user command always takes precedence over the source's initial autoplay
    /// setting. Keep early taps until a player layer becomes available.
    func requestPlayback(_ shouldPlay: Bool, layer: KSPlayerLayer?) {
        cancelPendingPlayback()
        autoPlayApplied = true
        isPlaying = shouldPlay
        guard let layer else {
            pendingPlaybackRequest = shouldPlay
            return
        }
        if shouldPlay {
            layer.play()
        } else {
            layer.pause()
        }
    }

    func handleProgress(
        current: TimeInterval,
        total: TimeInterval,
        savedSeconds: TimeInterval,
        player: KSVideoPlayer.Coordinator,
        onProgress: (TimeInterval) -> Void
    ) {
        guard current.isFinite, current >= 0 else { return }

        if savedSeconds > 1, !hasAppliedResumeSeek, total > 1.5,
           let layer = player.playerLayer {
            // Coordinator.seek(time:) unconditionally uses isSeekedAutoPlay.
            // Restoring a position must preserve a deliberate pause instead.
            hasAppliedResumeSeek = true
            layer.seek(time: savedSeconds, autoPlay: isPlaying) { _ in }
            return
        }

        if savedSeconds > 5, !hasReachedStartPlayTime {
            guard current >= savedSeconds - 2 else { return }
            hasReachedStartPlayTime = true
        }

        onProgress(current)
    }

    func handleState(
        layer: KSPlayerLayer,
        state: KSPlayerState,
        url: URL,
        autoPlay: Bool,
        onNaturalSize: (CGSize) -> Void
    ) {
        if state == .error {
            AppLogger.log("player error state isFile=\(url.isFileURL) state=\(state)")
        }
        if stateLogBudget > 0 {
            stateLogBudget -= 1
            AppLogger.log("player state=\(state) isPlaying=\(state.isPlaying)")
        }

        if state == .paused || state == .error || state == .playedToTheEnd {
            cancelPendingPlayback()
        }
        isPlaying = pendingPlaybackRequest ?? state.isPlaying

        if let requested = pendingPlaybackRequest,
           state == .readyToPlay || state == .bufferFinished {
            pendingPlaybackRequest = nil
            enqueueInitialPlayback(requested, layer: layer)
        } else if !autoPlayApplied, state == .bufferFinished {
            autoPlayApplied = true
            enqueueInitialPlayback(autoPlay, layer: layer)
        }

        let size = layer.player.naturalSize
        if !naturalSizeReported, size.width > 0, size.height > 0 {
            naturalSizeReported = true
            onNaturalSize(size)
        }
    }

    private func enqueueInitialPlayback(_ shouldPlay: Bool, layer: KSPlayerLayer) {
        initialPlaybackTask?.cancel()
        // KSPlayer invokes delegates from state.willSet. Calling play/pause
        // synchronously here lets that older state overwrite the nested command.
        initialPlaybackTask = Task { @MainActor [weak self, weak layer] in
            guard !Task.isCancelled, let self, let layer else { return }
            self.initialPlaybackTask = nil
            self.isPlaying = shouldPlay
            AppLogger.log("autoplay enforced: \(shouldPlay ? "play" : "pause")")
            if shouldPlay {
                layer.play()
            } else {
                layer.pause()
            }
        }
    }
}
