import SwiftUI
import KSPlayer
import Han1meShared
import UIKit
import AVFoundation

/// SwiftUI 包装 KSPlayer 的底层 `KSVideoPlayer`（仅显示视频内容，无内置 UI），控件层完全
/// 自己拼装但都通过 `KSVideoPlayer.Coordinator` 的 **public API** 操作（`seek(time:)` /
/// `skip(interval:)` / `playbackRate` / `isScaleAspectFill` / `playbackVolume` /
/// `state.isPlaying` / `timemodel.currentTime/totalTime`），所以播放/暂停/倍速/aspect
/// mode/进度都跟 KSPlayer 内部完全同步。
///
/// 不用上游 `KSVideoPlayerView` 的原因：它内部带 `.preferredColorScheme(.dark)` 这是
/// SwiftUI PreferenceKey，会一直 propagate 到 root window，**嵌套 NavigationStack 不能
/// 隔离**，会让外层整个 app 进入 dark mode。`KSVideoPlayerViewBuilder` 是 internal enum
/// 也用不了。
///
/// 通过 `@Binding isFullscreen` 让外部容器（VideoDetailView）控制 player 形态。
/// **关键**：始终在 SwiftUI view tree 同一位置，仅靠外层 frame 切换大小,
/// view identity 不变 → KSPlayerLayer 复用 → 视频不重新加载，进度不丢失。
@MainActor
struct KSPlayerView: View {
    let snapshot: VideoDetailScreenSnapshot
    @Binding var isFullscreen: Bool
    let onProgress: (TimeInterval) -> Void
    let onPlaybackEnded: () -> Void
    /// Optional: invoked whenever the controls overlay shows / hides. Lets
    /// the parent slide the navigation bar in / out together with the
    /// player's HUD so they always animate as one.
    let onControlsVisibilityChanged: (Bool) -> Void
    /// Optional: invoked when the user taps the back button drawn inside
    /// the player's controls overlay. The system back button has been
    /// removed (parent hides the navigation bar entirely), so this is the
    /// player's only way back.
    let onBack: () -> Void
    /// Optional: invoked the first time the underlying media reports a
    /// non-zero natural size. Lets the parent decide whether the video is
    /// landscape or portrait so it can pick the right fullscreen
    /// orientation lock (a portrait video locked to landscape would render
    /// as a tall letterbox between black bars).
    let onNaturalSize: (CGSize) -> Void
    let onSelectEpisode: (String) -> Void
    let onFlushProgress: () -> Void

    @StateObject private var playerSession = KSPlayerSession()
    private var coordinator: KSVideoPlayer.Coordinator { playerSession.coordinator }
    @StateObject private var playbackState = KSPlayerPlaybackStateCoordinator()
    @State private var showsControls = true
    @State private var isPlaybackLocked = false
    @State private var activeControlMenu: String?
    @State private var showsEpisodes = false
    @State private var displayMode: KSPlayerDisplayMode = .fit
    @AppStorage("player_lock_position") private var storedLockPosition = KSPlayerLockPosition.bottomLeft.rawValue
    @AppStorage("player_shows_skip_buttons") private var showsSkipButtons = true
    @AppStorage("player_transport_position") private var playerTransportPosition = KSPlayerTransportPosition.center.rawValue
    @AppStorage("player_double_tap_center_width") private var doubleTapCenterWidth = KSPlayerDoubleTapZones.defaultCenterWidth
    @AppStorage("player_control_scale") private var storedControlScale = 1.0
    @AppStorage("player_transport_control_scale") private var storedTransportScale = 1.0
    @AppStorage("player_control_viewport") private var storedControlViewport = ""
    @StateObject private var frameCapture = KSPlayerFrameCapture()
    @StateObject private var videoHealthMonitor = KSPlayerVideoHealthMonitor()
    @State private var hideControlsTask: Task<Void, Never>?
    @State private var isBoosted = false
    @State private var savedPlaybackRate: Float = 1.0
    /// User-picked playback source (quality). Nil = use the snapshot's
    /// default-marked source via primarySource(). Wired up from the
    /// quality menu in bottomBar; switching value re-evaluates `body` and
    /// rebuilds KSVideoPlayer with the new url.
    @State private var selectedSourceID: String?
    @State private var playbackResumeSeconds: TimeInterval?
    @State private var shouldAutoPlayCurrentSource: Bool?
    @State private var shouldResumeAfterBackground = false
    @State private var hasPausedForBackground = false
    @State private var wasPlayingBeforeInactive: Bool?
    /// Whether the player should auto-play on entering the detail page,
    /// or wait paused for the user to tap play. Mirrors PreferencesStore's
    /// auto_play_on_enter key (default ON).
    @AppStorage("auto_play_on_enter") private var autoPlayOnEnter: Bool = true
    @AppStorage("auto_lower_quality") private var autoLowerQuality: Bool = false
    @AppStorage("tap_progress_bar_to_seek") private var tapProgressBarToSeek: Bool = true
    @AppStorage("double_tap_seeking") private var doubleTapSeeking: Bool = true
    @AppStorage("double_tap_seek_seconds") private var doubleTapSeekSeconds: Int = 10
    @AppStorage("reverse_double_tap_seeking") private var reverseDoubleTapSeeking: Bool = false
    @AppStorage("brightness_swipe_gesture") private var brightnessSwipeGesture: Bool = true
    @AppStorage("volume_swipe_gesture") private var volumeSwipeGesture: Bool = true
    /// 长按 boost 倍速。读 `long_press_speed_times` —— `PreferencesStore` 已经预留
    /// 这个 key（KMP 端 `IosPreferencesStorage` 用 NSUserDefaults，所以 Swift
    /// `@AppStorage` 直接读到同一份值）。Settings 现在把"长按倍速"绑定到这个 key。
    @AppStorage("long_press_speed_times") private var storedBoostPlaybackRate: Double = 2.0

    // MARK: - Slider state
    /// 进度条本地预览值。播放回调只在未拖动且没有待确认 seek 时同步；
    /// seek 目标需连续得到两次接近目标的播放时间回报后才解除保护。
    @State private var sliderValue: TimeInterval = 0
    @State private var isSliderEditing = false
    @State private var pendingSeek = KSPlayerPendingSeek()
    @State private var pendingSeekTimeoutTask: Task<Void, Never>?
    @State private var lastSeekCommitTarget: TimeInterval?
    @State private var lastSeekCommitAt = Date.distantPast

    // MARK: - Swipe gesture state
    @State private var dragState: KSPlayerDragKind = .none
    @State private var dragStartProgressSeconds: TimeInterval = 0
    @State private var dragTargetProgressSeconds: TimeInterval = 0
    @State private var dragStartBrightness: CGFloat = 0
    @State private var dragCurrentBrightness: CGFloat = 0
    @State private var dragStartVolume: Float = 0
    @State private var dragCurrentVolume: Float = 0
    /// 长按 timer。finger 落下后启动；移动 > 12pt 或 finger 抬起时 cancel。
    @State private var longPressTask: Task<Void, Never>?
    /// 当前手势是否已经决定走 swipe 路径（以避免长按 timer 重复 schedule）。
    @State private var hasMovedToSwipe = false
    @State private var swipeOriginTranslation = CGSize.zero
    /// Locks an intentionally disabled vertical swipe until finger-up so a
    /// curved movement cannot later be reclassified as horizontal seeking.
    @State private var ignoresCurrentSwipe = false
    /// 双指 pinch 进行中。SwiftUI 在多指环境下可能让 single-finger DragGesture(0)
    /// 也 fire onChanged 但**不 fire onEnded**（被 MagnificationGesture 抢走），
    /// 导致 longPress timer 触发 boost 后 endBoost() 永远不调 → boost 卡住。
    /// 这个 flag 让 pinch 一开始就 cancel/退出 boost，并且 timer fire 前 double-check。
    @State private var isPinching = false

    // MARK: - Hardware volume key feedback
    /// SystemVolumeController suppresses iOS's own volume HUD while the
    /// player is on screen — without a replacement, hardware volume key
    /// presses would have no visible feedback. This observer + HUD pair
    /// fills that gap: KVO on AVAudioSession.outputVolume fires whenever
    /// the system volume changes, and we show our own bar (skipping the
    /// case where the change came from our own swipe-volume gesture,
    /// which already shows the same top-slot feedback.
    @StateObject private var volumeObserver = SystemVolumeObserver()
    @State private var volumeStepNormalizer = KSPlayerVolumeStepNormalizer()
    @State private var isVolumeNormalizationActive = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playerStatusBarInset) private var statusBarInset
    @Environment(\.scenePhase) private var scenePhase
    @State private var sceneIsActive = true
    @State private var isPlayerMounted = false
    @State private var physicalVolumeHUDActive = false
    @State private var physicalVolumeHUDHideTask: Task<Void, Never>?

    // MARK: - Buffering / loading feedback
    /// Combines the underlying AVPlayer's `timeControlStatus` with
    /// KSPlayerState. AVFoundation gives precise waiting and range data for
    /// the default engine, while KSPlayerState keeps loading feedback working
    /// if KSPlayer falls back to its FFmpeg engine.
    @StateObject private var statusObserver = AVPlayerStatusObserver()
    @StateObject private var networkSpeedSampler = KSPlayerNetworkSpeedSampler()
    @StateObject private var loadingHUDController = KSPlayerLoadingHUDController()
    @StateObject private var adaptiveQualityController = KSPlayerAdaptiveQualityController()
    @State private var currentSpeedText: String?
    @State private var speedSampleTask: Task<Void, Never>?
    @State private var playerPreparationTask: Task<Void, Never>?
    @State private var playerReadyProgressTask: Task<Void, Never>?
    @State private var playerRebuildGeneration = 0
    @State private var preparedPlayerURL: URL?
    @State private var doubleTapSeekFeedback: KSPlayerSeekFeedback?
    @State private var doubleTapSeekHUDHideTask: Task<Void, Never>?
    @State private var playbackActionFeedback: String?
    @State private var playbackActionHideTask: Task<Void, Never>?
    @State private var rendererDiagnosticBudget = 8

    init(
        snapshot: VideoDetailScreenSnapshot,
        isFullscreen: Binding<Bool>,
        onProgress: @escaping (TimeInterval) -> Void = { _ in },
        onPlaybackEnded: @escaping () -> Void = {},
        onControlsVisibilityChanged: @escaping (Bool) -> Void = { _ in },
        onBack: @escaping () -> Void = {},
        onNaturalSize: @escaping (CGSize) -> Void = { _ in },
        onSelectEpisode: @escaping (String) -> Void = { _ in },
        onFlushProgress: @escaping () -> Void = {}
    ) {
        self.snapshot = snapshot
        self._isFullscreen = isFullscreen
        self.onProgress = onProgress
        self.onPlaybackEnded = onPlaybackEnded
        self.onControlsVisibilityChanged = onControlsVisibilityChanged
        self.onBack = onBack
        self.onNaturalSize = onNaturalSize
        self.onSelectEpisode = onSelectEpisode
        self.onFlushProgress = onFlushProgress
    }

    var body: some View {
        let _ = Self.configureKSPlayerGlobalsOnce
        Group {
            if let activeSource = activeSource,
               let url = URL(string: activeSource.url) {
                playerWithControls(url: url)
            } else {
                emptyPlaceholder
            }
        }
        .background(Color.black)
        .clipped()
    }

    // MARK: - Player + controls

    @ViewBuilder
    private func playerWithControls(url: URL) -> some View {
        let playerCoordinator = coordinator
        let generation = playerRebuildGeneration
        let options = KSPlayerOptionsFactory.make(
            autoPlay: false,
            playbackRate: savedPlaybackRate,
            referer: AppDomain.currentHomeURL
        )

        // GeometryReader wraps KSVideoPlayer (alone, not the whole ZStack) so the
        // DragGesture handler can see the player's own size — needed to decide
        // whether a vertical swipe started on the LEFT half (brightness) or the
        // RIGHT half (volume), and to scale a horizontal swipe to a sensible
        // seek delta. KSVideoPlayer is the only child of this GeometryReader,
        // no branching, so view identity is preserved.
        ZStack {
            GeometryReader { proxy in
                let videoFrame = displayMode.frame(width: Double(proxy.size.width), height: Double(proxy.size.height))
                KSVideoPlayer(coordinator: playerCoordinator, url: url, options: options)
                    .onPlay { current, total in
                        guard acceptsPlayerCallback(from: playerCoordinator, generation: generation, url: url) else { return }
                        handlePlaybackProgress(current: current, total: total)
                    }
                    .onFinish { layer, error in
                        guard acceptsPlayerCallback(from: playerCoordinator, generation: generation, url: url),
                              playerCoordinator.playerLayer === layer else { return }
                        handlePlaybackFinished(error: error)
                    }
                    .onStateChanged { layer, state in
                        guard acceptsPlayerCallback(from: playerCoordinator, generation: generation, url: url),
                              playerCoordinator.playerLayer === layer else { return }
                        handlePlayerState(layer: layer, state: state, url: url)
                    }
                    .id(playerRebuildGeneration)
                    .frame(width: CGFloat(videoFrame.width), height: CGFloat(videoFrame.height))
                    .position(x: proxy.size.width / 2, y: proxy.size.height / 2)
                    // Attach gestures to the video layer, NOT to the outer ZStack.
                    // Otherwise outer .onTapGesture(count: 1) raced with Buttons /
                    // Menu inside controlsOverlay — tapping the "1x" rate menu was
                    // both opening the menu AND toggling showsControls, so the
                    // controls (and the menu) immediately disappeared together.
                    // Now Button / Menu inside controlsOverlay handle their taps
                    // first (they sit on top in z-order); empty overlay gaps pass
                    // through to the video layer's gestures below.
                    .modifier(
                        KSPlayerGestureModifier(
                            onDoubleTap: { handleDoubleTap(at: $0, in: proxy.size) },
                            onSingleTap: handleSingleTap,
                            onPinchChanged: handlePinchChanged,
                            onPinchEnded: handlePinchEnded,
                            onDragChanged: { handlePressOrSwipe($0, in: proxy.size) },
                            onDragEnded: handlePressOrSwipeEnded
                        )
                    )
                    .allowsHitTesting(!isPlaybackLocked)
            }

            if showsControls && !isPlaybackLocked && !showsEpisodes {
                controlsOverlay
                    .transition(reduceMotion ? .identity : .opacity)
            }

            if isPlaybackLocked {
                playbackUnlockOverlay
                    .transition(reduceMotion ? .identity : .opacity)
                    .zIndex(3)
            }

            // Gestures and their transient HUDs are disabled while playback is locked.
            if !isPlaybackLocked {
                topFeedbackLayer
            }

            if videoHealthMonitor.suspectsStall && !isPlaybackLocked && !showsEpisodes {
                VStack {
                    Spacer()
                    HStack(spacing: 12) {
                        Text("检测到视频出帧可能停滞").font(.caption)
                        Button("恢复画面") {
                            videoHealthMonitor.recoverDisplay(player: coordinator.playerLayer?.player)
                        }
                        .font(.caption.weight(.semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(12)
                    .ksPlayerGlassPanel(cornerRadius: 12)
                    .padding(.bottom, 112)
                }
                .zIndex(4)
            }

            if showsEpisodes && !isPlaybackLocked {
                KSPlayerEpisodesDrawer(
                    title: snapshot.playlistName ?? "系列影片",
                    videos: snapshot.playlistVideos,
                    currentVideoCode: snapshot.videoCode,
                    controlScale: controlScale,
                    onSelect: selectEpisode,
                    onDismiss: dismissEpisodes
                )
                .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                .zIndex(5)
            }

            if case let .failed(message) = statusObserver.phase {
                KSPlayerErrorHUD(message: message, onRetry: retryPlayback)
                    .transition(reduceMotion ? .identity : .opacity)
            }
        }
        .modifier(
            KSPlayerLifecycleModifier(
                volumeObserver: volumeObserver,
                isWaitingForPlayback: statusObserver.isWaitingForPlayback,
                isPlaying: playbackState.isPlaying,
                onAppear: handlePlayerAppear,
                onDisappear: handlePlayerDisappear,
                onWaitingChanged: handleWaitingChanged,
                onPhysicalVolumeChanged: handlePhysicalVolumeChanged,
                onAudioRouteChanged: handleAudioRouteChanged,
                onScenePhaseChanged: handleScenePhaseChanged,
                onDiagnostics: logPlayerDiagnostics
            )
        )
        .sheet(item: $frameCapture.frame) { captured in
            KSPlayerFramePreview(image: captured.image)
        }
        .alert("截图失败", isPresented: Binding(
            get: { frameCapture.errorMessage != nil },
            set: { if !$0 { frameCapture.errorMessage = nil; scheduleAutoHide() } }
        )) { Button("好") { frameCapture.errorMessage = nil; scheduleAutoHide() } }
        message: { Text(frameCapture.errorMessage ?? "无法截取当前画面。") }
        .onValueChange(of: frameCapture.frame != nil) { presented in
            if !presented { scheduleAutoHide() }
        }
        .onValueChange(of: frameCapture.isCapturing) { capturing in
            if !capturing { scheduleAutoHide() }
        }
        .onValueChange(of: displayMode) { _ in
            applyDisplayMode()
            videoHealthMonitor.resetGracePeriod()
        }
        .onValueChange(of: isFullscreen) { _ in
            activeControlMenu = nil
            dismissEpisodes()
            videoHealthMonitor.resetGracePeriod()
        }
        .onValueChange(of: isPlaybackLocked) { locked in
            activeControlMenu = nil
            if locked { showsEpisodes = false; cancelTransientGestures() }
        }
        .onValueChange(of: playbackState.isPlaying) { isPlaying in
            if !isPlaying { onFlushProgress() }
            if isPlaying {
                startSpeedSampling()
            } else if !statusObserver.isWaitingForPlayback {
                stopSpeedSampling(clearSpeed: true)
            }
            if !isPlaying && !isPlaybackLocked {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                    showsControls = true
                }
                onControlsVisibilityChanged(true)
            }
            scheduleAutoHide()
        }
    }

    // MARK: - Playback coordination

    private func handlePlaybackProgress(current: TimeInterval, total: TimeInterval) {
        statusObserver.recordProgressClock(engine: coordinator.playerLayer?.player, reported: current)
        guard coordinator.playerLayer?.state != .playedToTheEnd else { return }
        let boundedCurrent = current.isFinite ? max(0, current) : 0
        let hadPendingSeek = pendingSeek.target != nil
        let staleProgress = pendingSeek.shouldIgnoreProgress(boundedCurrent)
        if hadPendingSeek && !staleProgress {
            pendingSeekTimeoutTask?.cancel()
            pendingSeekTimeoutTask = nil
        }
        playbackState.handleProgress(
            current: current,
            total: total,
            savedSeconds: playbackResumeSeconds
                ?? TimeInterval(snapshot.playbackPositionMillis) / 1000,
            player: coordinator,
            onProgress: { seconds in
                guard !staleProgress else { return }
                let accepted = seconds.isFinite ? max(0, seconds) : 0
                // Hidden controls do not need ten whole-view refreshes per second.
                if showsControls && !isPlaybackLocked && !showsEpisodes,
                   !isSliderEditing, abs(sliderValue - accepted) >= 0.25 {
                    sliderValue = accepted
                }
                statusObserver.updateProgress(
                    current: accepted,
                    total: total,
                    fallbackBufferedUntil: coordinator.playerLayer?.player.playableTime ?? 0
                )
                onProgress(accepted)
                if let resumeSeconds = playbackResumeSeconds, resumeSeconds.isFinite {
                    let resumeLimit = total.isFinite && total > 1.5 ? max(0, total - 0.5) : max(0, resumeSeconds)
                    if accepted + 2 >= min(max(resumeSeconds, 0), resumeLimit) {
                        playbackResumeSeconds = nil
                    }
                }
            }
        )
    }

    private func commitSeek(to requestedTarget: TimeInterval) {
        commitSeek(to: requestedTarget, source: "slider")
    }

    private func commitSeek(to requestedTarget: TimeInterval, source: String) {
        let total = max(TimeInterval(coordinator.timemodel.totalTime), 0)
        guard total > 0, requestedTarget.isFinite, let layer = coordinator.playerLayer else { return }
        let target = min(max(requestedTarget, 0), total)
        if let lastSeekCommitTarget,
           abs(lastSeekCommitTarget - target) < 0.05,
           Date().timeIntervalSince(lastSeekCommitAt) < 0.18 {
            AppLogger.log("player seek kind=user stage=dedup src=\(source) target=\(target) \(KSPlayerPlaybackDiagnostics.snapshot(layer.player))")
            return
        }
        videoHealthMonitor.resetGracePeriod()
        playbackState.cancelResumeSeekForUserAction()
        lastSeekCommitTarget = target
        lastSeekCommitAt = Date()
        pendingSeekTimeoutTask?.cancel()
        pendingSeek.begin(target)
        let generation = pendingSeek.generation
        AppLogger.log(
            "player seek kind=user stage=req src=\(source) gen=\(generation) " +
            "lyr=\(KSPlayerPlaybackDiagnostics.objectID(layer)) target=\(target) asked=\(requestedTarget) " +
            "ui=\(coordinator.timemodel.currentTime) preview=\(sliderValue) scene=\(scenePhase) " +
            KSPlayerPlaybackDiagnostics.snapshot(layer.player)
        )
        sliderValue = target
        isSliderEditing = false
        layer.seek(time: target, autoPlay: false) { finished in
            let eventUptime = AppLogger.isEnabled ? ProcessInfo.processInfo.systemUptime : nil
            Task { @MainActor in
                if let eventUptime {
                    AppLogger.log(
                        "player seek kind=user stage=done src=\(source) gen=\(generation) " +
                        "at=\(String(format: "%.3f", eventUptime)) ok=\(finished) " +
                        "live=\(isPlayerMounted && coordinator.playerLayer === layer && pendingSeek.generation == generation) " +
                        "lyr=\(KSPlayerPlaybackDiagnostics.objectID(layer)) target=\(target) " +
                        KSPlayerPlaybackDiagnostics.snapshot(layer.player)
                    )
                }
                guard isPlayerMounted, coordinator.playerLayer === layer,
                      pendingSeek.generation == generation else { return }
                playbackState.completeUserSeek(layer: layer)
            }
        }
        pendingSeekTimeoutTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 2_500_000_000)
            guard !Task.isCancelled,
                  pendingSeek.generation == generation,
                  pendingSeek.target == target else { return }
            AppLogger.log(
                "player seek kind=user stage=timeout src=\(source) gen=\(generation) " +
                "lyr=\(KSPlayerPlaybackDiagnostics.objectID(layer)) target=\(target) " +
                KSPlayerPlaybackDiagnostics.snapshot(layer.player)
            )
            playbackState.completeUserSeek(layer: layer)
            pendingSeek.clear()
            pendingSeekTimeoutTask = nil
            sliderValue = TimeInterval(coordinator.timemodel.currentTime)
        }
        scheduleAutoHide()
    }

    private func preparePlayer(for url: URL, replacing oldLayer: KSPlayerLayer? = nil) {
        guard isPlayerMounted else { return }
        if oldLayer == nil, preparedPlayerURL == url { return }
        playerPreparationTask?.cancel()
        playerPreparationTask = Task { @MainActor in
            for _ in 0..<40 {
                guard !Task.isCancelled, isPlayerMounted else { return }
                if let layer = coordinator.playerLayer, layer.url == url {
                    let isReplacement = oldLayer.map { $0 !== layer } ?? true
                    if isReplacement {
                        preparedPlayerURL = url
                        playerPreparationTask = nil
                        layer.prepareToPlay()
                        return
                    }
                }
                try? await Task.sleep(nanoseconds: 25_000_000)
            }
            playerPreparationTask = nil
            AppLogger.log("player prepare timed out host=\(url.host ?? "unknown")")
        }
    }

    private func handlePlayerState(layer: KSPlayerLayer, state: KSPlayerState, url: URL) {
        guard isPlayerMounted, URL(string: activeSource?.url ?? "") == url else { return }
        applyDisplayMode(to: layer.player)
        if rendererDiagnosticBudget > 0 {
            rendererDiagnosticBudget -= 1
            logPlayerDiagnostics("state state=\(state)")
        }
        statusObserver.handleKSPlayerState(state)
        playbackState.handleState(
            layer: layer,
            state: state,
            url: url,
            autoPlay: shouldAutoPlayCurrentSource ?? autoPlayOnEnter,
            onNaturalSize: onNaturalSize
        )
        if state == .readyToPlay {
            playerReadyProgressTask?.cancel()
            playerReadyProgressTask = Task { @MainActor in
                await Task.yield()
                guard !Task.isCancelled, isPlayerMounted,
                      coordinator.playerLayer === layer,
                      URL(string: activeSource?.url ?? "") == url else { return }
                playerReadyProgressTask = nil
                handlePlaybackProgress(
                    current: layer.player.currentPlaybackTime,
                    total: layer.player.duration
                )
            }
        }
        let avPlayer = networkSpeedSampler.avPlayer(from: layer.player)
        // KSPlayer disables this in KSAVPlayerView. Apple's own waiting
        // controller is better at avoiding rapid play/stall oscillation on a
        // slow connection, while KSPlayer still owns the outer state machine.
        avPlayer?.automaticallyWaitsToMinimizeStalling = true
        statusObserver.observe(avPlayer)
        if sceneIsActive {
            handleRebufferTransition(isBuffering: state == .buffering)
            if state == .bufferFinished {
                adaptiveQualityController.markPlayable()
            }
        }
    }

    private func handlePlaybackFinished(error: Error?) {
        if let error {
            AppLogger.log("player finish error=\(error.localizedDescription)")
            statusObserver.reportFailure(error)
        } else {
            onPlaybackEnded()
        }
    }

    // MARK: - Gesture coordination

    private func handleDoubleTap(at location: CGPoint, in size: CGSize) {
        if isBoosted { endBoost() }
        guard size.width > 0 else { return }

        let tappedMiddle = KSPlayerDoubleTapZones.isInCenter(
            x: Double(location.x),
            width: Double(size.width),
            centerWidth: doubleTapCenterWidth
        )
        if !doubleTapSeeking || tappedMiddle {
            togglePlayPause()
            scheduleAutoHide()
            return
        }

        let total = TimeInterval(coordinator.timemodel.totalTime)
        guard total > 0 else { return }

        let current = TimeInterval(coordinator.timemodel.currentTime)
        let tappedLeftSide = KSPlayerDoubleTapZones.isOnLeft(
            x: Double(location.x),
            width: Double(size.width),
            centerWidth: doubleTapCenterWidth
        )
        let seekInterval = TimeInterval(max(5, min(doubleTapSeekSeconds, 60)))
        let conventionalDelta: TimeInterval = tappedLeftSide ? -seekInterval : seekInterval
        let requestedDelta = reverseDoubleTapSeeking ? -conventionalDelta : conventionalDelta
        let target = min(max(current + requestedDelta, 0), total)

        commitSeek(to: target, source: "double-tap")
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) {
            doubleTapSeekFeedback = KSPlayerSeekFeedback(
                delta: target - current,
                target: target,
                total: total
            )
        }
        doubleTapSeekHUDHideTask?.cancel()
        doubleTapSeekHUDHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 700_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                doubleTapSeekFeedback = nil
            }
        }
        scheduleAutoHide()
    }

    private func handleSingleTap() {
        if isBoosted { endBoost() }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { showsControls.toggle() }
        AppLogger.log("gesture: tap controls=\(showsControls ? "show" : "hide")")
        logPlayerDiagnostics("controls-tap")
        onControlsVisibilityChanged(showsControls)
        scheduleAutoHide()
    }

    private func handlePinchChanged() {
        isPinching = true
        longPressTask?.cancel()
        longPressTask = nil
        if isBoosted { endBoost() }
    }

    private func handlePinchEnded(_ value: CGFloat) {
        isPinching = false
        if isBoosted { endBoost() }
        if !isFullscreen, value > 1.15 {
            AppLogger.log("gesture: pinch fullscreen=on")
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { isFullscreen = true }
        } else if isFullscreen, value < 0.85 {
            AppLogger.log("gesture: pinch fullscreen=off")
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) { isFullscreen = false }
        }
    }

    // MARK: - Player lifecycle

    private func handlePlayerAppear() {
        guard !isPlayerMounted else { return }
        isPlayerMounted = true
        sceneIsActive = scenePhase == .active
        rendererDiagnosticBudget = 8
        isPlaybackLocked = false
        scheduleAutoHide()
        SystemVolumeController.acquire()
        let initialVolume = SystemVolumeController.currentVolume()
        volumeStepNormalizer.reset(to: initialVolume)
        isVolumeNormalizationActive = true
        volumeObserver.start()
        volumeObserver.refreshOutputVolume(initialVolume, suppressChangesFor: 0.35)
        playbackState.resetForMount()
        playbackState.setLifecyclePlaybackAllowed(scenePhase != .background)
        networkSpeedSampler.reset()
        currentSpeedText = nil
        let shouldInitiallyPlay = shouldAutoPlayCurrentSource ?? autoPlayOnEnter
        playbackState.setInitialPlaybackIntent(shouldInitiallyPlay)
        if sceneIsActive {
            statusObserver.setPlaybackRequested(shouldInitiallyPlay)
        } else if scenePhase == .background {
            shouldResumeAfterBackground = shouldInitiallyPlay
            statusObserver.setPlaybackRequested(false)
            playbackState.requestPlayback(false, layer: coordinator.playerLayer)
        } else {
            statusObserver.setPlaybackRequested(shouldInitiallyPlay)
        }
        statusObserver.observe(networkSpeedSampler.avPlayer(from: coordinator.playerLayer?.player))
        startSpeedSampling()
        handleWaitingChanged(statusObserver.isWaitingForPlayback)
        if let sourceURL = activeSource.flatMap({ URL(string: $0.url) }) {
            preparedPlayerURL = nil
            preparePlayer(for: sourceURL)
        }
        AppLogger.log("player mount autoPlayOnEnter=\(autoPlayOnEnter) ksAutoPlay=\(KSOptions.isAutoPlay) probe=off")
    }

    private func handlePlayerDisappear() {
        isPlayerMounted = false
        sceneIsActive = false
        shouldResumeAfterBackground = false
        hasPausedForBackground = false
        wasPlayingBeforeInactive = nil
        onFlushProgress()
        videoHealthMonitor.stop()
        frameCapture.cancel()
        showsEpisodes = false
        isPlaybackLocked = false
        activeControlMenu = nil
        playbackState.beginMediaTransition()
        playerReadyProgressTask?.cancel()
        playerReadyProgressTask = nil
        playerPreparationTask?.cancel()
        playerPreparationTask = nil
        preparedPlayerURL = nil
        cancelTransientGestures()
        hideControlsTask?.cancel()
        hideControlsTask = nil
        SystemVolumeController.release()
        isVolumeNormalizationActive = false
        volumeStepNormalizer.reset(to: SystemVolumeController.currentVolume())
        SystemVolumeController.clearPendingProgrammaticWrites()
        volumeObserver.stop()
        physicalVolumeHUDHideTask?.cancel()
        physicalVolumeHUDHideTask = nil
        speedSampleTask?.cancel()
        speedSampleTask = nil
        doubleTapSeekHUDHideTask?.cancel()
        doubleTapSeekHUDHideTask = nil
        playbackActionHideTask?.cancel()
        playbackActionHideTask = nil
        playbackActionFeedback = nil
        pendingSeekTimeoutTask?.cancel()
        pendingSeekTimeoutTask = nil
        pendingSeek.clear()
        doubleTapSeekFeedback = nil
        physicalVolumeHUDActive = false
        currentSpeedText = nil
        isSliderEditing = false
        dragState = .none
        ignoresCurrentSwipe = false
        loadingHUDController.cancel()
        adaptiveQualityController.clearNotice()
        coordinator.playerLayer?.pause()
    }

    /// System UI can cancel a touch sequence without delivering onEnded.
    /// Discard seek previews here; only a completed user gesture commits a seek.
    private func cancelTransientGestures() {
        longPressTask?.cancel()
        longPressTask = nil
        if isBoosted { endBoost() }
        pendingSeekTimeoutTask?.cancel()
        pendingSeekTimeoutTask = nil
        pendingSeek.clear()
        dragState = .none
        isSliderEditing = false
        sliderValue = TimeInterval(coordinator.timemodel.currentTime)
        hasMovedToSwipe = false
        ignoresCurrentSwipe = false
        isPinching = false
    }

    private func handleScenePhaseChanged(_ phase: ScenePhase) {
        sceneIsActive = phase == .active
        playbackState.setLifecyclePlaybackAllowed(phase != .background)
        if phase == .active {
            let actual = SystemVolumeController.currentVolume()
            volumeStepNormalizer.reset(to: actual)
            SystemVolumeController.clearPendingProgrammaticWrites()
            volumeObserver.refreshOutputVolume(actual, suppressChangesFor: 0.35)
            isVolumeNormalizationActive = true
            wasPlayingBeforeInactive = nil
            hasPausedForBackground = false
            if shouldResumeAfterBackground {
                shouldResumeAfterBackground = false
                statusObserver.setPlaybackRequested(true)
                playbackState.requestPlayback(true, layer: coordinator.playerLayer)
            }
            handleWaitingChanged(statusObserver.isWaitingForPlayback)
            startSpeedSampling()
            if showsControls { scheduleAutoHide() }
            return
        }

        if phase == .inactive {
            if wasPlayingBeforeInactive == nil {
                wasPlayingBeforeInactive = playbackState.playbackIntentForLifecycle
            }
            handleRebufferTransition(isBuffering: false)
        } else if phase == .background {
            if !shouldResumeAfterBackground {
                shouldResumeAfterBackground = (wasPlayingBeforeInactive ?? false) || playbackState.playbackIntentForLifecycle
            }
            wasPlayingBeforeInactive = nil
            handleRebufferTransition(isBuffering: false)
        }
        onFlushProgress()
        stopSpeedSampling()
        loadingHUDController.cancel()
        adaptiveQualityController.clearNotice()
        if phase == .background && !hasPausedForBackground {
            hasPausedForBackground = true
            statusObserver.setPlaybackRequested(false)
            playbackState.requestPlayback(false, layer: coordinator.playerLayer)
        }
        isVolumeNormalizationActive = false
        volumeStepNormalizer.reset(to: SystemVolumeController.currentVolume())
        SystemVolumeController.clearPendingProgrammaticWrites()
        cancelTransientGestures()
        hideControlsTask?.cancel()
        hideControlsTask = nil
        physicalVolumeHUDHideTask?.cancel()
        physicalVolumeHUDHideTask = nil
        physicalVolumeHUDActive = false
        doubleTapSeekHUDHideTask?.cancel()
        doubleTapSeekHUDHideTask = nil
        doubleTapSeekFeedback = nil
        playbackActionHideTask?.cancel()
        playbackActionHideTask = nil
        playbackActionFeedback = nil
    }

    /// Snapshots renderer state only; playback intent is coordinated above.
    private func logPlayerDiagnostics(_ event: String) {
        guard AppLogger.isEnabled else { return }
        guard let player = coordinator.playerLayer?.player else {
            AppLogger.log("player renderer event=\(event) engine=none controls=\(showsControls) \(KSPlayerPlaybackDiagnostics.snapshot(nil))")
            return
        }
        let playbackTime = player.currentPlaybackTime
        let controls = showsControls
        let trace = "\(KSPlayerPlaybackDiagnostics.snapshot(player)) " +
            "lyr=\(KSPlayerPlaybackDiagnostics.objectID(coordinator.playerLayer)) " +
            "ui=\(coordinator.timemodel.currentTime) preview=\(sliderValue) edit=\(isSliderEditing) " +
            "pending=\(pendingSeek.target ?? .nan) gen=\(pendingSeek.generation)"
        if let avPlayer = player as? KSAVPlayer {
            let renderer = avPlayer.playerLayer
            AppLogger.log(
                "player renderer event=\(event) engine=av rnd=\(KSPlayerPlaybackDiagnostics.objectID(renderer)) " +
                    "attached=\(renderer.player === avPlayer.player) ready=\(renderer.isReadyForDisplay) " +
                    "inWindow=\(avPlayer.view?.window != nil) " +
                    "bounds=\(renderer.bounds.width)x\(renderer.bounds.height) " +
                    "video=\(renderer.videoRect.width)x\(renderer.videoRect.height) " +
                    "rate=\(avPlayer.player.rate) timeControl=\(avPlayer.player.timeControlStatus.rawValue) " +
                    "itemStatus=\(avPlayer.player.currentItem?.status.rawValue ?? -1) " +
                    "time=\(playbackTime) controls=\(controls) \(trace)"
            )
        } else {
            AppLogger.log(
                "player renderer event=\(event) engine=other ready=\(player.isReadyToPlay) " +
                    "time=\(playbackTime) controls=\(controls) \(trace)"
            )
        }
    }

    private func handleWaitingChanged(_ waiting: Bool) {
        guard sceneIsActive else {
            if !waiting { loadingHUDController.update(isWaiting: false) }
            return
        }
        if waiting {
            startSpeedSampling()
            if statusObserver.phase == .buffering {
                handleRebufferTransition(isBuffering: true)
            }
        } else {
            if !playbackState.isPlaying { stopSpeedSampling(clearSpeed: true) }
            handleRebufferTransition(isBuffering: false)
        }
        loadingHUDController.update(isWaiting: waiting)
    }

    private func handlePhysicalVolumeChanged() {
        let observed = volumeObserver.outputVolume
        if let writeSource = SystemVolumeController.consumeProgrammaticUpdate(observed) {
            if writeSource == .gesture {
                volumeStepNormalizer.reset(to: observed)
                return
            }
            let normalized = volumeStepNormalizer.process(observed: observed)
            if normalized.shouldWrite {
                SystemVolumeController.setNormalizedVolume(normalized.target)
            }
            guard isVolumeNormalizationActive else {
                volumeStepNormalizer.reset(to: observed)
                return
            }
            showPhysicalVolumeFeedback()
            return
        }
        guard isVolumeNormalizationActive else {
            volumeStepNormalizer.reset(to: observed)
            return
        }

        let normalized = volumeStepNormalizer.process(observed: observed)
        if normalized.shouldWrite {
            SystemVolumeController.setNormalizedVolume(normalized.target)
            AppLogger.log(
                "player output-volume change normalized observed=\(observed) target=\(normalized.target) step=0.05"
            )
        }
        showPhysicalVolumeFeedback()
    }

    private func showPhysicalVolumeFeedback() {
        physicalVolumeHUDActive = true
        physicalVolumeHUDHideTask?.cancel()
        physicalVolumeHUDHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                physicalVolumeHUDActive = false
            }
        }
    }

    private func handleAudioRouteChanged() {
        let actual = SystemVolumeController.currentVolume()
        volumeStepNormalizer.reset(to: actual)
        SystemVolumeController.clearPendingProgrammaticWrites()
        volumeObserver.refreshOutputVolume(actual)
        AppLogger.log("player audio route changed; volume baseline reset=\(actual)")
    }

    // MARK: - Loading / volume feedback

    private var loadingHUD: some View {
        KSPlayerLoadingHUD(phase: statusObserver.phase, speedText: currentSpeedText)
    }

    private var physicalVolumeHUD: some View {
        KSPlayerValueHUD(
            systemImage: volumeObserver.outputVolume <= 0.001 ? "speaker.slash.fill" : "speaker.wave.2.fill",
            label: "音量",
            value: volumeObserver.outputVolume
        )
    }

    /// All transient playback feedback shares one top-aligned slot. A single
    /// priority chain prevents unrelated HUDs from appearing in different
    /// parts of the video or covering one another.
    @ViewBuilder
    private var topFeedbackLayer: some View {
        VStack(spacing: 8) {
            if dragState != .none {
                switch dragState {
                case .seek:
                    let total = max(TimeInterval(coordinator.timemodel.totalTime), 1)
                    KSPlayerSeekHUD(
                        delta: dragTargetProgressSeconds - dragStartProgressSeconds,
                        target: dragTargetProgressSeconds,
                        total: total
                    )
                case .brightness:
                    KSPlayerValueHUD(systemImage: "sun.max.fill", label: "亮度", value: Float(dragCurrentBrightness))
                case .volume:
                    KSPlayerValueHUD(
                        systemImage: dragCurrentVolume <= 0.001 ? "speaker.slash.fill" : "speaker.wave.2.fill",
                        label: "音量",
                        value: dragCurrentVolume
                    )
                case .none:
                    EmptyView()
                }
            } else if physicalVolumeHUDActive {
                physicalVolumeHUD
            } else if let feedback = doubleTapSeekFeedback {
                KSPlayerSeekHUD(delta: feedback.delta, target: feedback.target, total: feedback.total)
            } else if let playbackActionFeedback {
                Label(playbackActionFeedback, systemImage: playbackActionFeedback == "正在播放" ? "play.fill" : "pause.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .ksPlayerGlassPanel(cornerRadius: 18)
            } else if isBoosted {
                boostHint
            } else if let automaticQualityNotice = adaptiveQualityController.noticeQuality {
                KSPlayerQualityNotice(quality: automaticQualityNotice)
            } else if loadingHUDController.isVisible {
                loadingHUD
            } else {
                EmptyView()
            }
            Spacer(minLength: 0)
        }
        .padding(.top, isFullscreen ? 48 : statusBarInset + 58)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .allowsHitTesting(false)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: dragState)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: physicalVolumeHUDActive)
    }

    // MARK: - Network speed sampling

    private func startSpeedSampling() {
        guard sceneIsActive,
              speedSampleTask == nil,
              playbackState.isPlaying || statusObserver.isWaitingForPlayback else { return }
        speedSampleTask = Task { @MainActor in
            while !Task.isCancelled {
                let speedText = networkSpeedSampler.sample(
                    player: coordinator.playerLayer?.player
                )
                if currentSpeedText != speedText { currentSpeedText = speedText }
                // Auxiliary frame probing is disabled: output attachment/removal
                // closely preceded the observed playback-clock jumps.
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    private func stopSpeedSampling(clearSpeed: Bool = false) {
        speedSampleTask?.cancel()
        speedSampleTask = nil
        videoHealthMonitor.stop()
        if clearSpeed {
            networkSpeedSampler.reset()
            currentSpeedText = nil
        }
    }

    private func playerControlViewport(in proxy: GeometryProxy) -> KSPlayerControlViewport {
        let horizontalInset: CGFloat = isFullscreen ? max(16, max(proxy.safeAreaInsets.leading, proxy.safeAreaInsets.trailing)) : 16
        let topInset: CGFloat = isFullscreen ? max(5, proxy.safeAreaInsets.top) : max(4, statusBarInset + 4)
        let bottomInset = max(14, proxy.safeAreaInsets.bottom)
        return KSPlayerControlViewport(
            width: Double(max(1, proxy.size.width - 2 * horizontalInset)),
            height: Double(max(1, proxy.size.height - topInset - bottomInset)),
            isFullscreen: isFullscreen,
            hasQuality: snapshot.playbackSources.count > 1,
            hasEpisodes: !snapshot.playlistVideos.isEmpty
        )
    }

    private func controlLayout(in viewport: KSPlayerControlViewport) -> KSPlayerControlLayout {
        viewport.layout(
            component: storedControlScale,
            transport: storedTransportScale,
            showsSkipButtons: showsSkipButtons,
            lockPosition: lockPosition,
            transportPosition: KSPlayerTransportPosition(rawValue: playerTransportPosition) ?? .center
        )
    }

    private var controlsOverlay: some View {
        GeometryReader { proxy in
            let viewport = playerControlViewport(in: proxy)
            let layout = controlLayout(in: viewport)
            KSPlayerControlsOverlay(
                title: snapshot.title,
                playbackSources: snapshot.playbackSources,
                activeSource: activeSource,
                coordinator: coordinator,
                isFullscreen: $isFullscreen,
                isPlaybackLocked: $isPlaybackLocked,
                isPlaying: playbackState.isPlaying,
                sliderValue: $sliderValue,
                isSliderEditing: $isSliderEditing,
                bufferedFraction: statusObserver.bufferedFraction,
                allowsTapSeeking: tapProgressBarToSeek,
                savedPlaybackRate: $savedPlaybackRate,
                displayMode: $displayMode,
                controlScale: CGFloat(layout.componentScale),
                transportScale: CGFloat(layout.transportScale),
                lockPosition: lockPosition,
                transportPosition: KSPlayerTransportPosition(rawValue: playerTransportPosition) ?? .center,
                showsSkipButtons: showsSkipButtons,
                seekSeconds: max(5, min(doubleTapSeekSeconds, 60)),
                speedText: currentSpeedText,
                isCapturing: frameCapture.isCapturing,
                hasEpisodes: !snapshot.playlistVideos.isEmpty,
                onBack: onBack,
                onTogglePlayPause: togglePlayPause,
                onSkip: skipPlayback,
                onCapture: captureFrame,
                onOpenEpisodes: openEpisodes,
                onSelectSource: {
                    switchPlaybackSource(to: $0, automatically: false)
                    scheduleAutoHide()
                },
                onSeekCommit: commitSeek,
                onCancelAutoHide: { hideControlsTask?.cancel() },
                onScheduleAutoHide: scheduleAutoHide,
                activePopupMenu: $activeControlMenu
            )
            .task(id: viewport.encoded) {
                if storedControlViewport != viewport.encoded { storedControlViewport = viewport.encoded }
            }
        }
    }

    private var controlScale: CGFloat {
        CGFloat(KSPlayerControlSizing.normalized(storedControlScale, range: KSPlayerControlSizing.storedComponentScaleRange))
    }

    private var lockPosition: KSPlayerLockPosition {
        KSPlayerLockPosition(rawValue: storedLockPosition) ?? .bottomLeft
    }

    private var playbackUnlockOverlay: some View {
        GeometryReader { proxy in
            let layout = controlLayout(in: playerControlViewport(in: proxy))
            KSPlayerPositionedLockButton(
                position: lockPosition, isLocked: true, scale: CGFloat(layout.componentScale),
                horizontalInset: isFullscreen ? max(16, max(proxy.safeAreaInsets.leading, proxy.safeAreaInsets.trailing)) : 16,
                bottomInset: max(14, proxy.safeAreaInsets.bottom)
            ) {
                isPlaybackLocked = false
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) { showsControls = true }
                onControlsVisibilityChanged(true)
                scheduleAutoHide()
            }
        }
    }

    private func applyDisplayMode(to player: MediaPlayerProtocol? = nil) {
        let target = player ?? coordinator.playerLayer?.player
        switch displayMode {
        case .fit: target?.contentMode = .scaleAspectFit
        case .fill: target?.contentMode = .scaleAspectFill
        default: target?.contentMode = .scaleToFill
        }
    }

    private func skipPlayback(_ delta: TimeInterval) {
        guard !isPlaybackLocked else { return }
        let current = pendingSeek.target ?? coordinator.playerLayer?.player.currentPlaybackTime ?? sliderValue
        commitSeek(to: current + delta, source: "skip")
    }

    private func captureFrame() {
        activeControlMenu = nil
        showsEpisodes = false
        hideControlsTask?.cancel()
        frameCapture.capture(player: coordinator.playerLayer?.player)
    }

    private func openEpisodes() {
        guard !snapshot.playlistVideos.isEmpty, !isPlaybackLocked else { return }
        activeControlMenu = nil
        cancelTransientGestures()
        hideControlsTask?.cancel()
        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.9)) { showsEpisodes = true }
    }

    private func dismissEpisodes() {
        withAnimation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.9)) { showsEpisodes = false }
        scheduleAutoHide()
    }

    private func selectEpisode(_ videoCode: String) {
        guard videoCode != snapshot.videoCode else { dismissEpisodes(); return }
        onFlushProgress()
        frameCapture.cancel()
        playbackState.requestPlayback(false, layer: coordinator.playerLayer)
        dismissEpisodes()
        onSelectEpisode(videoCode)
    }

    private var boostHint: some View {
        KSPlayerBoostHint(rate: effectiveBoostRate)
    }

    private var emptyPlaceholder: some View {
        KSPlayerEmptyPlaceholder()
    }

    // MARK: - Helpers

    private func primarySource() -> VideoPlaybackSourceRow? {
        snapshot.playbackSources.first(where: { $0.isDefault }) ?? snapshot.playbackSources.first
    }

    /// The source currently being played: user-picked one if set, else
    /// the snapshot's default source. Used both as the URL provider for
    /// KSVideoPlayer and as the indicator-checkmark target in the
    /// quality menu.
    private var activeSource: VideoPlaybackSourceRow? {
        if let id = selectedSourceID,
           let picked = snapshot.playbackSources.first(where: { $0.id == id }) {
            return picked
        }
        return primarySource()
    }

    private func acceptsPlayerCallback(from player: KSVideoPlayer.Coordinator, generation: Int, url: URL) -> Bool {
        isPlayerMounted && player === coordinator && generation == playerRebuildGeneration
            && preparedPlayerURL == url && URL(string: activeSource?.url ?? "") == url
    }

    /// A saved snapshot is only authoritative until startup recovery finishes.
    private var positionForMediaTransition: TimeInterval {
        let saved = playbackResumeSeconds ?? TimeInterval(snapshot.playbackPositionMillis) / 1000
        let current = coordinator.playerLayer?.player.currentPlaybackTime
        let reported = pendingSeek.target
            ?? (playbackState.isRestoringPosition ? saved : nil)
            ?? current.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
            ?? sliderValue
        return reported.isFinite ? max(0, reported) : 0
    }

    private func switchPlaybackSource(to source: VideoPlaybackSourceRow, automatically: Bool) {
        guard activeSource?.id != source.id else { return }
        let current = positionForMediaTransition
        let oldLayer = coordinator.playerLayer
        videoHealthMonitor.stop()
        frameCapture.cancel()
        playerReadyProgressTask?.cancel()
        playerReadyProgressTask = nil
        playbackResumeSeconds = current
        shouldAutoPlayCurrentSource = playbackState.playbackIntentForLifecycle
        coordinator.playerLayer?.pause()
        savedPlaybackRate = coordinator.playbackRate
        selectedSourceID = source.id
        preparedPlayerURL = nil
        pendingSeekTimeoutTask?.cancel()
        pendingSeekTimeoutTask = nil
        pendingSeek.clear()
        playbackState.beginMediaTransition()
        playbackState.setInitialPlaybackIntent(shouldAutoPlayCurrentSource ?? false)
        playerSession.replaceCoordinator()
        playerRebuildGeneration &+= 1
        if let url = URL(string: source.url) { preparePlayer(for: url, replacing: oldLayer) }
        statusObserver.resetForNewMedia()
        statusObserver.setPlaybackRequested(shouldAutoPlayCurrentSource ?? false)
        networkSpeedSampler.reset()
        adaptiveQualityController.resetForNewSource()

        if automatically {
            adaptiveQualityController.showAutomaticChange(to: source.label)
        } else {
            adaptiveQualityController.clearNotice()
        }
        AppLogger.log("quality switch source=\(source.label) automatic=\(automatically) resume=\(current)")
    }

    private func retryPlayback() {
        guard let source = activeSource, let url = URL(string: source.url),
              let layer = coordinator.playerLayer else { return }
        let current = positionForMediaTransition
        videoHealthMonitor.stop()
        frameCapture.cancel()
        playerReadyProgressTask?.cancel()
        playerReadyProgressTask = nil
        playbackResumeSeconds = current
        shouldAutoPlayCurrentSource = true
        savedPlaybackRate = coordinator.playbackRate
        pendingSeekTimeoutTask?.cancel()
        pendingSeekTimeoutTask = nil
        pendingSeek.clear()
        playbackState.beginMediaTransition()
        playbackState.setInitialPlaybackIntent(true)
        statusObserver.clearFailure()
        statusObserver.setPlaybackRequested(true)
        networkSpeedSampler.reset()
        adaptiveQualityController.resetForNewSource()
        layer.pause()
        playerSession.replaceCoordinator()
        playerRebuildGeneration &+= 1
        preparedPlayerURL = nil
        preparePlayer(for: url, replacing: layer)
        AppLogger.log("player retry source=\(source.label) resume=\(current)")
    }

    private func handleRebufferTransition(isBuffering: Bool) {
        guard let lowerSource = adaptiveQualityController.sourceForRebufferTransition(
            isBuffering: isBuffering,
            enabled: autoLowerQuality,
            activeSource: activeSource,
            sources: snapshot.playbackSources
        ) else { return }
        switchPlaybackSource(to: lowerSource, automatically: true)
    }

    /// Unified down/move handler. Called from `DragGesture(minimumDistance: 0)`
    /// so we get an onChanged on every touch-down. First call starts a 0.4s
    /// long-press timer (=> startBoost); subsequent calls cancel that timer
    /// and switch to swipe handling once the finger moves > the threshold.
    private func handlePressOrSwipe(_ value: DragGesture.Value, in size: CGSize) {
        // Reserve the top and bottom edges for iOS system gestures
        // (status bar / Notification Center / Control Center pull-down,
        // home indicator swipe-up). When the touch STARTS in these strips,
        // ignore it entirely so a user dragging Control Center down from
        // the top doesn't accidentally crank the brightness, and a user
        // swiping up from the home indicator to go home doesn't seek.
        // Only meaningful in fullscreen (where the player covers those
        // areas), but harmless in inline.
        let topInset: CGFloat = 50
        let bottomInset: CGFloat = 34
        // Also reserve the left and right edges so a user starting a
        // swipe-to-go-back gesture (iOS UINavigationController interactive
        // pop) along the left edge doesn't get hijacked into a horizontal
        // seek. The right inset mirrors this for symmetry and to leave
        // room for any future system right-edge gesture.
        let leftInset: CGFloat = 24
        let rightInset: CGFloat = 24
        let startY = value.startLocation.y
        let startX = value.startLocation.x
        if startY < topInset || startY > size.height - bottomInset {
            return
        }
        if startX < leftInset || startX > size.width - rightInset {
            return
        }

        let swipeThreshold: CGFloat = 12
        let distance = hypot(value.translation.width, value.translation.height)

        // First call (just touched down)? Schedule the long-press boost.
        // Skip if a pinch is already in progress: SwiftUI may have routed
        // the touch-down to DragGesture(0) on a multi-finger gesture; we
        // don't want long-press to fire under those conditions.
        if longPressTask == nil && !hasMovedToSwipe && dragState == .none && !isBoosted && !isPinching {
            longPressTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 400_000_000)
                if !Task.isCancelled, !hasMovedToSwipe, !isPinching {
                    startBoost()
                }
            }
        }

        // If we're already in a swipe, keep updating it.
        if hasMovedToSwipe {
            handleSwipeChanged(value, in: size)
            return
        }

        // Once the boost is active the user committed to long-press mode;
        // do NOT switch to swipe just because their finger drifted a bit.
        // Boost ends naturally on finger up.
        if isBoosted {
            return
        }

        // Threshold crossed before boost started → it was a swipe gesture
        // all along. Cancel the pending boost timer and start swipe.
        if distance > swipeThreshold {
            longPressTask?.cancel()
            longPressTask = nil
            hasMovedToSwipe = true
            swipeOriginTranslation = value.translation
            handleSwipeChanged(value, in: size)
        }
    }

    /// Always called on finger-up. Cancels long-press timer; ALWAYS endBoost
    /// (so boost can never get stuck on); commits any in-progress swipe.
    private func handlePressOrSwipeEnded() {
        longPressTask?.cancel()
        longPressTask = nil
        if isBoosted { endBoost() }
        if dragState != .none {
            handleSwipeEnded()
        }
        hasMovedToSwipe = false
        swipeOriginTranslation = .zero
        ignoresCurrentSwipe = false
    }

    /// First swipe-onChanged call (after the 12pt threshold) decides the kind
    /// based on dominant axis & start location. Subsequent calls update the
    /// active dimension only.
    private func handleSwipeChanged(_ value: DragGesture.Value, in size: CGSize) {
        guard !ignoresCurrentSwipe else { return }
        if dragState == .none {
            // Decide direction: vertical vs horizontal based on dominant axis.
            let dx = value.translation.width
            let dy = value.translation.height
            switch KSPlayerGestureClassifier.decision(translationX: dx, translationY: dy) {
            case .horizontalSeek:
                dragState = .seek
                dragStartProgressSeconds = TimeInterval(coordinator.timemodel.currentTime)
                dragTargetProgressSeconds = dragStartProgressSeconds
                sliderValue = dragStartProgressSeconds
                // Reuse the slider's editing guard so playback-time updates do
                // not overwrite the live swipe preview.
                isSliderEditing = true
            case .verticalAdjustment:
                let onLeftHalf = value.startLocation.x < size.width / 2
                if onLeftHalf {
                    guard brightnessSwipeGesture else {
                        ignoresCurrentSwipe = true
                        return
                    }
                    dragState = .brightness
                    dragStartBrightness = UIScreen.main.brightness
                    dragCurrentBrightness = dragStartBrightness
                } else {
                    guard volumeSwipeGesture else {
                        ignoresCurrentSwipe = true
                        return
                    }
                    dragState = .volume
                    dragStartVolume = SystemVolumeController.currentVolume()
                    dragCurrentVolume = dragStartVolume
                }
            case .undecided:
                return
            }
            // While a swipe is active, do not auto-hide the overlay HUD.
            hideControlsTask?.cancel()
        }

        let translationX = value.translation.width - swipeOriginTranslation.width
        let translationY = value.translation.height - swipeOriginTranslation.height
        switch dragState {
        case .seek:
            // Map only post-classification movement to progress, so crossing
            // the gesture threshold does not create a sudden seek jump.
            let total = TimeInterval(coordinator.timemodel.totalTime)
            guard total > 0, size.width > 0 else { return }
            let fraction = translationX / size.width
            let secondsDelta = TimeInterval(fraction) * total * 0.5
            dragTargetProgressSeconds = max(0, min(total, dragStartProgressSeconds + secondsDelta))
            sliderValue = dragTargetProgressSeconds
        case .brightness:
            guard size.height > 0 else { return }
            let fraction = -translationY / size.height
            dragCurrentBrightness = max(0, min(1, dragStartBrightness + fraction))
            UIScreen.main.brightness = dragCurrentBrightness
        case .volume:
            guard size.height > 0 else { return }
            let fraction = -Float(translationY / size.height)
            dragCurrentVolume = max(0, min(1, dragStartVolume + fraction))
            SystemVolumeController.setVolume(dragCurrentVolume)
        case .none:
            break
        }
    }

    private func handleSwipeEnded() {
        if dragState == .seek {
            commitSeek(to: dragTargetProgressSeconds, source: "swipe")
        }
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
            dragState = .none
        }
        scheduleAutoHide()
    }

    private func togglePlayPause() {
        let wasActivelyPlaying = playbackState.isPlaying
        let wasPlaying = playbackState.playbackIntentForLifecycle
        AppLogger.log("gesture: toggle play/pause was=\(wasPlaying ? "playing" : "paused")")
        playbackActionFeedback = wasPlaying ? "已暂停" : "正在播放"
        playbackActionHideTask?.cancel()
        playbackActionHideTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 750_000_000)
            guard !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) {
                playbackActionFeedback = nil
            }
        }
        if scenePhase != .active {
            wasPlayingBeforeInactive = !wasPlaying
        }
        if wasActivelyPlaying {
            onFlushProgress()
        }
        statusObserver.setPlaybackRequested(!wasPlaying)
        playbackState.requestPlayback(!wasPlaying, layer: coordinator.playerLayer)
    }

    private func startBoost() {
        guard !isBoosted else { return }
        savedPlaybackRate = coordinator.playbackRate
        coordinator.playbackRate = effectiveBoostRate
        AppLogger.log("gesture: long-press boost start x\(effectiveBoostRate)")
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { isBoosted = true }
    }

    private func endBoost() {
        guard isBoosted else { return }
        coordinator.playbackRate = savedPlaybackRate
        AppLogger.log("gesture: long-press boost end")
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { isBoosted = false }
    }

    /// Boost 倍速从 `long_press_speed_times` setting 读；防御性 clamp 到 [1.0, 3.0]
    /// 避免外部异常值（默认 2.0；slider 上限 3.0）。
    private var effectiveBoostRate: Float {
        let v = Float(storedBoostPlaybackRate)
        return min(max(v, 1.0), 3.0)
    }

    private func scheduleAutoHide() {
        hideControlsTask?.cancel()
        hideControlsTask = nil
        guard showsControls, playbackState.isPlaying, !isPlaybackLocked,
              !isSliderEditing, activeControlMenu == nil,
              !showsEpisodes, !frameCapture.isCapturing, frameCapture.frame == nil,
              frameCapture.errorMessage == nil else { return }
        hideControlsTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 4_500_000_000)
            guard !Task.isCancelled, playbackState.isPlaying, !isPlaybackLocked,
                  !isSliderEditing, activeControlMenu == nil,
              !showsEpisodes, !frameCapture.isCapturing, frameCapture.frame == nil,
              frameCapture.errorMessage == nil else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.16)) {
                showsControls = false
            }
            onControlsVisibilityChanged(false)
        }
    }

    /// KSPlayer 一次性配置后台音频会话；是否播放由协调器的明确意图决定。
    private static let configureKSPlayerGlobalsOnce: Void = {
        KSOptions.setAudioSession()
    }()
}
