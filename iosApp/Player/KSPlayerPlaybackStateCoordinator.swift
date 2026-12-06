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
    private var pendingResumeTarget: TimeInterval?
    private var resumeSeekAttempts = 0
    private var resumeSeekRetryTask: Task<Void, Never>?
    private var resumeSeekAttemptID = 0
    private var landingProgressFloor: TimeInterval?
    private var mediaGeneration = 0
    private var naturalSizeReported = false
    private var autoPlayApplied = false
    private var initialPlaybackIntent: Bool?
    private var pendingPlaybackRequest: Bool?
    private var initialPlaybackTask: Task<Void, Never>?
    private var lifecycleAllowsPlayback = true
    private var explicitlyPaused = false
    private var stateLogBudget = 0

    var isRestoringPosition: Bool { !hasReachedStartPlayTime }

    var playbackIntentForLifecycle: Bool {
        pendingPlaybackRequest ?? initialPlaybackIntent ?? isPlaying
    }

    func resetForMount() {
        cancelPendingPlayback()
        mediaGeneration &+= 1
        hasReachedStartPlayTime = false
        hasAppliedResumeSeek = false
        pendingResumeTarget = nil
        resumeSeekAttempts = 0
        resumeSeekRetryTask?.cancel()
        resumeSeekRetryTask = nil
        resumeSeekAttemptID &+= 1
        landingProgressFloor = nil
        naturalSizeReported = false
        isPlaying = false
        autoPlayApplied = false
        initialPlaybackIntent = nil
        explicitlyPaused = false
        stateLogBudget = 8
    }

    func beginMediaTransition() {
        cancelPendingPlayback()
        mediaGeneration &+= 1
        hasReachedStartPlayTime = false
        hasAppliedResumeSeek = false
        pendingResumeTarget = nil
        resumeSeekAttempts = 0
        resumeSeekRetryTask?.cancel()
        resumeSeekRetryTask = nil
        resumeSeekAttemptID &+= 1
        landingProgressFloor = nil
        naturalSizeReported = false
        autoPlayApplied = false
        initialPlaybackIntent = nil
        isPlaying = false
        explicitlyPaused = false
        stateLogBudget = 8
    }

    func setLifecyclePlaybackAllowed(_ allowed: Bool) {
        lifecycleAllowsPlayback = allowed
        if !allowed {
            initialPlaybackTask?.cancel()
            initialPlaybackTask = nil
        }
    }

    func setInitialPlaybackIntent(_ shouldPlay: Bool) {
        guard !autoPlayApplied else { return }
        initialPlaybackIntent = shouldPlay
    }

    func cancelResumeSeekForUserAction() {
        let shouldPlay = playbackIntentForLifecycle
        initialPlaybackTask?.cancel()
        initialPlaybackTask = nil
        pendingPlaybackRequest = shouldPlay
        initialPlaybackIntent = nil
        autoPlayApplied = true
        mediaGeneration &+= 1
        resumeSeekAttemptID &+= 1
        resumeSeekRetryTask?.cancel()
        resumeSeekRetryTask = nil
        pendingResumeTarget = nil
        landingProgressFloor = nil
        hasAppliedResumeSeek = true
        hasReachedStartPlayTime = true
    }

    func completeUserSeek(layer: KSPlayerLayer) {
        applyInitialPlaybackIfNeeded(layer: layer)
    }

    func cancelPendingPlayback() {
        initialPlaybackTask?.cancel()
        initialPlaybackTask = nil
        pendingPlaybackRequest = nil
    }

    /// Manual intent wins, but a play request waits until a saved position has
    /// either been restored or deliberately abandoned.
    func requestPlayback(_ shouldPlay: Bool, layer: KSPlayerLayer?) {
        explicitlyPaused = !shouldPlay
        initialPlaybackTask?.cancel()
        initialPlaybackTask = nil
        autoPlayApplied = true
        if hasReachedStartPlayTime {
            initialPlaybackIntent = nil
        } else {
            initialPlaybackIntent = shouldPlay
        }
        guard let layer else {
            pendingPlaybackRequest = shouldPlay
            isPlaying = false
            return
        }
        if !hasReachedStartPlayTime {
            pendingPlaybackRequest = shouldPlay
            isPlaying = false
            if !shouldPlay { layer.pause() }
            return
        }
        if shouldPlay && !lifecycleAllowsPlayback {
            pendingPlaybackRequest = true
            isPlaying = false
            return
        }
        pendingPlaybackRequest = nil
        isPlaying = shouldPlay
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
        onProgress: @escaping (TimeInterval) -> Void
    ) {
        guard current.isFinite, current >= 0 else { return }
        let usableTotal = total.isFinite && total > 1.5
            ? total
            : max(2, savedSeconds.isFinite ? savedSeconds + 0.5 : current + 0.5)
        if hasReachedStartPlayTime {
            if let landingFloor = landingProgressFloor {
                let tolerance = max(0.25, min(2, landingFloor * 0.03))
                guard current >= landingFloor - tolerance else { return }
                landingProgressFloor = nil
            }
            onProgress(current)
            return
        }

        if pendingResumeTarget == nil {
            pendingResumeTarget = savedSeconds.isFinite
                ? min(max(savedSeconds, 0), max(0, usableTotal - 0.5))
                : 0
        }
        guard let target = pendingResumeTarget else { return }

        if target <= 1 {
            finishResumeAtPosition(current, landingFloor: nil, onProgress: onProgress, layer: player.playerLayer)
            return
        }

        let confirmationTolerance = max(0.25, min(2, target * 0.03))
        if current >= target - confirmationTolerance {
            finishResumeAtPosition(current, landingFloor: nil, onProgress: onProgress, layer: player.playerLayer)
            return
        }

        if !hasAppliedResumeSeek {
            guard let layer = player.playerLayer else { return }
            guard resumeSeekAttempts < 2 else {
                finishResumeAtPosition(current, landingFloor: nil, onProgress: onProgress, layer: layer)
                AppLogger.log("resume seek exhausted; continuing from current position")
                return
            }
            hasAppliedResumeSeek = true
            resumeSeekAttempts += 1
            resumeSeekAttemptID &+= 1
            let attemptID = resumeSeekAttemptID
            let generation = mediaGeneration
            Self.logResumeSeek("req", target: target, layer: layer, attemptID: attemptID, generation: generation)
            scheduleResumeSeekRetry(
                after: 3_000_000_000,
                target: target,
                player: player,
                layer: layer,
                attemptID: attemptID,
                generation: generation,
                onProgress: onProgress
            )
            layer.seek(time: target, autoPlay: false) { [weak self, weak layer] finished in
                let eventUptime = AppLogger.isEnabled ? ProcessInfo.processInfo.systemUptime : nil
                Task { @MainActor [weak self, weak layer] in
                    Self.logResumeSeek(
                        "done", target: target, layer: layer, attemptID: attemptID, generation: generation,
                        finished: finished,
                        live: self?.mediaGeneration == generation && self?.resumeSeekAttemptID == attemptID
                            && self?.hasReachedStartPlayTime == false,
                        eventUptime: eventUptime
                    )
                    guard let self, let layer,
                          self.mediaGeneration == generation,
                          self.resumeSeekAttemptID == attemptID,
                          !self.hasReachedStartPlayTime else { return }
                    self.resumeSeekRetryTask?.cancel()
                    self.resumeSeekRetryTask = nil
                    if finished {
                        self.finishResumeAtPosition(
                            target,
                            landingFloor: target,
                            onProgress: onProgress,
                            layer: layer
                        )
                    } else if self.resumeSeekAttempts < 2 {
                        self.hasAppliedResumeSeek = false
                        self.scheduleResumeSeekRetry(
                            after: 400_000_000,
                            target: target,
                            player: player,
                            layer: layer,
                            attemptID: attemptID,
                            generation: generation,
                            onProgress: onProgress
                        )
                    } else {
                        let current = layer.player.currentPlaybackTime
                        let safeCurrent = current.isFinite && current >= 0 ? current : 0
                        self.finishResumeAtPosition(
                            safeCurrent,
                            landingFloor: nil,
                            onProgress: onProgress,
                            layer: layer
                        )
                        AppLogger.log("resume seek failed twice; continuing from current position")
                    }
                }
            }
        }
    }

    // Keep this breadcrumb Foundation-only: the coordinator is also compiled
    // against a small KSPlayer stub by the standalone playback-state tests.
    private static func logResumeSeek(
        _ stage: String,
        target: TimeInterval,
        layer: KSPlayerLayer?,
        attemptID: Int,
        generation: Int,
        finished: Bool? = nil,
        live: Bool = true,
        eventUptime: TimeInterval? = nil
    ) {
        guard AppLogger.isEnabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let layerID = layer.map { "0x" + String(UInt(bitPattern: ObjectIdentifier($0)), radix: 16) } ?? "none"
        let result = finished.map { $0 ? "true" : "false" } ?? "na"
        AppLogger.log(
            "player seek kind=resume stage=\(stage) diag=v1 gen=\(generation) attempt=\(attemptID) " +
            "lyr=\(layerID) target=\(target) wrap=\(layer?.player.currentPlaybackTime ?? .nan) " +
            "ok=\(result) live=\(live) at=\(String(format: "%.3f", eventUptime ?? now)) " +
            "up=\(String(format: "%.3f", now))"
        )
    }

    private func scheduleResumeSeekRetry(
        after delay: UInt64,
        target: TimeInterval,
        player: KSVideoPlayer.Coordinator,
        layer: KSPlayerLayer,
        attemptID: Int,
        generation: Int,
        onProgress: @escaping (TimeInterval) -> Void
    ) {
        resumeSeekRetryTask?.cancel()
        resumeSeekRetryTask = Task { @MainActor [weak self, weak layer] in
            try? await Task.sleep(nanoseconds: delay)
            guard !Task.isCancelled, let self, let layer,
                  self.mediaGeneration == generation,
                  self.resumeSeekAttemptID == attemptID,
                  !self.hasReachedStartPlayTime else { return }
            Self.logResumeSeek(
                delay == 3_000_000_000 ? "timeout" : "retry",
                target: target, layer: layer, attemptID: attemptID, generation: generation
            )
            self.resumeSeekRetryTask = nil
            if self.resumeSeekAttempts < 2 {
                self.hasAppliedResumeSeek = false
                let current = layer.player.currentPlaybackTime
                let safeCurrent = current.isFinite && current >= 0 ? current : 0
                self.handleProgress(
                    current: safeCurrent,
                    total: layer.player.duration,
                    savedSeconds: target,
                    player: player,
                    onProgress: onProgress
                )
            } else {
                self.resumeSeekAttemptID &+= 1
                let current = layer.player.currentPlaybackTime
                let safeCurrent = current.isFinite && current >= 0 ? current : 0
                self.finishResumeAtPosition(
                    safeCurrent,
                    landingFloor: nil,
                    onProgress: onProgress,
                    layer: layer
                )
                AppLogger.log("resume seek timed out twice; continuing from current position")
            }
        }
    }

    private func finishResumeAtPosition(
        _ position: TimeInterval,
        landingFloor: TimeInterval?,
        onProgress: (TimeInterval) -> Void,
        layer: KSPlayerLayer?
    ) {
        resumeSeekRetryTask?.cancel()
        resumeSeekRetryTask = nil
        resumeSeekAttemptID &+= 1
        hasReachedStartPlayTime = true
        pendingResumeTarget = nil
        landingProgressFloor = landingFloor
        onProgress(position)
        if let layer { applyInitialPlaybackIfNeeded(layer: layer) }
    }

    private func applyInitialPlaybackIfNeeded(layer: KSPlayerLayer) {
        guard hasReachedStartPlayTime else { return }
        let shouldPlay: Bool
        if let pendingPlaybackRequest {
            self.pendingPlaybackRequest = nil
            initialPlaybackIntent = nil
            shouldPlay = pendingPlaybackRequest
        } else {
            guard !autoPlayApplied else { return }
            shouldPlay = initialPlaybackIntent ?? false
            initialPlaybackIntent = nil
        }
        autoPlayApplied = true
        explicitlyPaused = !shouldPlay
        pendingPlaybackRequest = shouldPlay
        isPlaying = shouldPlay && lifecycleAllowsPlayback
        enqueueInitialPlayback(shouldPlay, layer: layer)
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

        if state == .error || state == .playedToTheEnd {
            cancelPendingPlayback()
        } else if state == .paused, pendingPlaybackRequest == nil {
            initialPlaybackIntent = nil
        }
        if state == .error {
            resumeSeekRetryTask?.cancel()
            resumeSeekRetryTask = nil
            resumeSeekAttemptID &+= 1
            pendingResumeTarget = nil
            hasAppliedResumeSeek = true
            hasReachedStartPlayTime = true
            autoPlayApplied = true
            initialPlaybackIntent = nil
        }
        if state.isPlaying && (!lifecycleAllowsPlayback || explicitlyPaused) {
            isPlaying = false
            suppressBackgroundPlayback(layer: layer)
        } else {
            isPlaying = hasReachedStartPlayTime && state.isPlaying
        }
        if state == .readyToPlay, !autoPlayApplied, initialPlaybackIntent == nil {
            initialPlaybackIntent = autoPlay
        }

        let size = layer.player.naturalSize
        if !naturalSizeReported, size.width > 0, size.height > 0 {
            naturalSizeReported = true
            onNaturalSize(size)
        }
    }

    private func enqueueInitialPlayback(_ shouldPlay: Bool, layer: KSPlayerLayer) {
        initialPlaybackTask?.cancel()
        let generation = mediaGeneration
        // KSPlayer invokes delegates from state.willSet. Calling play/pause
        // synchronously here lets that older state overwrite the nested command.
        initialPlaybackTask = Task { @MainActor [weak self, weak layer] in
            await Task.yield()
            guard !Task.isCancelled, let self, let layer,
                  self.mediaGeneration == generation else { return }
            self.initialPlaybackTask = nil
            guard self.lifecycleAllowsPlayback || !shouldPlay else {
                self.pendingPlaybackRequest = true
                self.isPlaying = false
                return
            }
            self.pendingPlaybackRequest = nil
            self.isPlaying = shouldPlay
            AppLogger.log("autoplay enforced: \(shouldPlay ? "play" : "pause")")
            if shouldPlay {
                layer.play()
            } else {
                layer.pause()
            }
        }
    }

    private func suppressBackgroundPlayback(layer: KSPlayerLayer) {
        let generation = mediaGeneration
        initialPlaybackTask?.cancel()
        initialPlaybackTask = Task { @MainActor [weak self, weak layer] in
            await Task.yield()
            guard !Task.isCancelled, let self, let layer,
                  self.mediaGeneration == generation,
                  (!self.lifecycleAllowsPlayback || self.explicitlyPaused) else { return }
            self.initialPlaybackTask = nil
            layer.pause()
        }
    }
}
