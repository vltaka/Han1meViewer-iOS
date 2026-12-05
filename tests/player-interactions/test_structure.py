"""Source-level contracts for the SwiftUI player interaction layer."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]


def source(path):
    return (ROOT / path).read_text()


class PlayerInteractionContracts(unittest.TestCase):
    def test_restyled_controls_keep_center_play_lock_and_upward_menus(self):
        controls = source("iosApp/Player/KSPlayerControlsOverlay.swift")
        view = source("iosApp/Player/KSPlayerView.swift")
        self.assertIn("@Binding var isPlaybackLocked: Bool", controls)
        for fragment in ("KSPlayerPositionedLockButton(", "position: lockPosition, isLocked: isPlaybackLocked, scale: controlScale", "horizontalInset: horizontalInset, bottomInset: bottomInset"):
            self.assertIn(fragment, controls)
        self.assertIn("position: lockPosition, isLocked: true, scale: CGFloat(layout.componentScale)", view)
        self.assertIn('Image(systemName: isPlaying ? "pause.fill" : "play.fill")', controls)
        self.assertIn(".allowsHitTesting(!isPlaybackLocked)", view)
        self.assertIn("if showsControls && !isPlaybackLocked && !showsEpisodes", view)
        menu = controls[controls.index("private struct KSPlayerAnchoredMenuButton:"):]
        self.assertIn(".overlay(alignment: .bottomTrailing)", menu)
        self.assertIn(".padding(.bottom, max(44, 44 * scale) + 6 * scale)", menu)
        self.assertIn("onScheduleAutoHide()", controls[controls.index("private func dismissPopupMenu()"):])

    def test_player_controls_are_unfilled_and_popups_use_clear_glass_without_slide_in(self):
        chrome = source("iosApp/Player/KSPlayerChrome.swift")
        controls = source("iosApp/Player/KSPlayerControlsOverlay.swift")
        view = source("iosApp/Player/KSPlayerView.swift")
        self.assertIn("func ksPlayerLiquidGlass<S: Shape>(in shape: S)", chrome)
        self.assertIn("if #available(iOS 26.0, *)", chrome)
        self.assertIn("glassEffect(.clear, in: shape)", chrome)
        self.assertNotIn("glassEffect(.regular", chrome)
        self.assertNotIn("background(.ultraThinMaterial", chrome)
        self.assertNotIn(".ksPlayerLiquidGlass(in: Circle())", chrome + controls)
        self.assertNotIn(".ksPlayerLiquidGlass(in: Capsule())", controls)
        self.assertNotIn(".buttonStyle(.borderedProminent)", chrome)
        self.assertIn(".frame(width: 34 * scale, height: 34 * scale)", chrome)
        self.assertIn(".frame(width: max(44, 44 * scale), height: max(44, 44 * scale))", chrome)
        self.assertIn(".frame(width: max(44, 56 * scale), height: max(44, 56 * scale))", controls)
        self.assertIn(".scale(scale: 0.96, anchor: .bottom)", controls)
        self.assertNotIn(".move(edge: .bottom)", controls)
        self.assertNotIn("Color.black.opacity(0.92)", controls)
        self.assertNotIn("Color.black.opacity(0.62)", chrome)
        self.assertIn(".transition(reduceMotion ? .identity : .opacity)", view)

    def test_transparent_center_button_retains_the_whole_touch_target(self):
        controls = source("iosApp/Player/KSPlayerControlsOverlay.swift")
        center = controls[controls.index("private func centerControls("):controls.index("private func skipButton(")]
        self.assertIn(".frame(width: max(44, 56 * scale), height: max(44, 56 * scale))\n                    .contentShape(Rectangle())", center)
        self.assertIn("onTogglePlayPause()", center)

    def test_bottom_transport_controls_share_the_action_row(self):
        controls = source("iosApp/Player/KSPlayerControlsOverlay.swift")
        body = controls[controls.index("var body: some View"):controls.index("private func centerControls(")]
        bottom = controls[controls.index("private func bottomControls("):controls.index("private func progressRow(")]
        sizing = source("iosApp/Player/KSPlayerPresentationSupport.swift")
        self.assertIn("includeTransportControls: transportPosition == .bottom", body)
        self.assertNotIn("if activePopupMenu == nil && transportPosition == .bottom", body)
        self.assertIn("centerControls(scale: transportScale)", bottom)
        self.assertIn("compactPlaybackOptionsMenu(scale: scale", bottom)
        self.assertIn('selectedID: "rate:\\(coordinator.playbackRate)"', controls)
        self.assertIn("availableWidth < 560", bottom)
        self.assertIn("needsBottomTransport ? transportRowWidth(scale) : 0", sizing)
        self.assertIn("chromeHeight(scale) + centerHeight + 12 <= height", sizing)

    def test_size_preferences_reach_live_controls_and_remain_independent(self):
        settings = source("iosApp/Features/Settings/SettingsView.swift")
        view = source("iosApp/Player/KSPlayerView.swift")
        for key in ("player_control_scale", "player_transport_control_scale"):
            with self.subTest(preference=key):
                self.assertIn(f'@AppStorage("{key}")', settings)
                self.assertIn(f'@AppStorage("{key}")', view)
        overlay = view[view.index("private var controlsOverlay:"):view.index("private var controlScale:")]
        self.assertIn("controlScale: CGFloat(layout.componentScale)", overlay)
        self.assertIn("transportScale: CGFloat(layout.transportScale)", overlay)
        self.assertIn(".task(id: viewport.encoded)", overlay)
        drawer = source("iosApp/Player/KSPlayerAuxiliaryControls.swift")
        self.assertIn('@AppStorage("player_episode_cover_scale")', drawer)
        self.assertIn("private var storedEpisodeCoverScale = 1.25", drawer)
        self.assertIn("Slider(value: episodeCoverScaleBinding", drawer)

    def test_fullscreen_status_keeps_time_and_speed_left_battery_right_and_menus_bounded(self):
        controls = source("iosApp/Player/KSPlayerControlsOverlay.swift")
        auxiliary = source("iosApp/Player/KSPlayerAuxiliaryControls.swift")
        self.assertIn("if isFullscreen {\n                            fullscreenInfoRow", controls)
        info_row = controls[controls.index("private func fullscreenInfoRow"):controls.index("@ViewBuilder\n    private func topBar")]
        self.assertIn("KSPlayerFullscreenStatusBar", info_row)
        self.assertIn("titleLabel", info_row)
        self.assertIn(".frame(maxWidth: .infinity, alignment: .center)", info_row)
        self.assertNotIn(".frame(width: sideReserve", info_row)
        for content in (controls, source("iosApp/Player/KSPlayerView.swift")):
            self.assertIn("let topInset: CGFloat = isFullscreen ? max(5, proxy.safeAreaInsets.top) : max(4, statusBarInset + 4)", content)
        status = auxiliary[auxiliary.index("struct KSPlayerFullscreenStatusBar:"):auxiliary.index("struct KSPlayerEpisodesDrawer:")]
        self.assertLess(status.index("Text(context.date"), status.index('Label(speedText'))
        self.assertLess(status.index('Label(speedText'), status.index('Image(systemName: batteryState'))
        self.assertLess(status.index('Text(batteryLevel'), status.index('Image(systemName: batteryState'))
        self.assertIn(r'.environment(\.layoutDirection, .leftToRight)', status)
        self.assertIn("Spacer(minLength: 8 * scale)", status)
        self.assertIn(".frame(maxWidth: .infinity, alignment: .leading)", status)
        self.assertIn("maxHeight: menuMaxHeight", controls)
        self.assertIn("220 * scale, maxHeight", controls)

    def test_legacy_player_status_chrome_preserves_content_theme_and_restores_on_exit(self):
        appearance = source("iosApp/Core/System/PlayerStatusBarAppearance.swift")
        app = source("iosApp/App/Han1meViewerApp.swift")
        self.assertIn(".modifier(AppContentAppearanceScope())", app)
        self.assertIn(r".environment(\.colorScheme, appColorScheme ?? inheritedColorScheme)", appearance)
        # The compensating SwiftUI theme belongs to the same legacy branch as
        # the UIKit dark override. Modern pages must inherit their native theme.
        legacy = appearance[appearance.index("private struct LegacyPlayerStatusBarAppearance:"):appearance.index("private struct LegacyPlayerStatusBarStyleBridge:")]
        self.assertIn("if #available(iOS 26.0, *) {\n            content\n        } else {", legacy)
        self.assertIn(r".environment(\.colorScheme, appColorScheme ?? inheritedColorScheme)", legacy)
        self.assertIn("LegacyPlayerStatusBarStyleBridge()", legacy)
        modern = appearance[appearance.index("private struct PlayerStatusBarAppearance:"):appearance.index("private struct LegacyPlayerStatusBarAppearance:")]
        self.assertNotIn(r".environment(\.colorScheme,", modern)
        self.assertIn(".modifier(LegacyPlayerStatusBarAppearance())", modern)
        self.assertEqual(appearance.count("LegacyPlayerStatusBarStyleBridge()"), 1)
        self.assertIn("page.overrideUserInterfaceStyle = .dark", appearance)
        self.assertIn("page.overrideUserInterfaceStyle = originalStyle", appearance)
        exit_handler = appearance[appearance.index("override func viewWillDisappear"):appearance.index("func applyAppearanceIfVisible")]
        self.assertIn("restoreAppearance()", exit_handler)
        self.assertIn("navigation.topViewController === controller", appearance)
        self.assertNotIn("preferredColorScheme(", appearance)
        self.assertNotIn("UIApplication.shared", appearance)
        self.assertNotIn("window?.overrideUserInterfaceStyle", appearance)

    def test_inline_page_extends_under_status_bar_without_a_separate_background(self):
        appearance = source("iosApp/Core/System/PlayerStatusBarAppearance.swift")
        self.assertIn("GeometryReader { safeArea in", appearance)
        self.assertIn(r".environment(\.playerStatusBarInset, isFullscreen ? 0 : safeArea.safeAreaInsets.top)", appearance)
        self.assertIn(".ignoresSafeArea(.container, edges: isFullscreen ? .all : .top)", appearance)
        self.assertNotIn("LinearGradient(", appearance)
        self.assertNotIn(".overlay", appearance)
        sidebar = source("iosApp/Features/VideoDetail/RelatedVideoComponents.swift")
        sidebar = sidebar[sidebar.index("struct TabletRelatedSidebar:"):sidebar.index("struct TabletRelatedVideoRow:")]
        self.assertIn(r"@Environment(\.playerStatusBarInset)", sidebar)
        self.assertIn(".padding(.top, statusBarInset)", sidebar)
        # Read the injected inset in a descendant, not in the modifier's owner.
        detail = source("iosApp/Features/VideoDetail/VideoDetailView.swift")
        self.assertNotIn(r"@Environment(\.playerStatusBarInset)", detail)
        for path, state in (
            ("iosApp/Features/VideoDetail/VideoDetailView.swift", "isPlayerFullscreen"),
            ("iosApp/Player/LocalVideoPlayerView.swift", "isFullscreen"),
        ):
            with self.subTest(path=path):
                page = source(path)
                self.assertIn(f".playerStatusBarAppearance(isFullscreen: {state})", page)
                self.assertIn(f".statusBarHidden({state})", page)

    def test_fullscreen_rotation_is_cancelled_and_released_on_exit(self):
        for path, state in (
            ("iosApp/Features/VideoDetail/VideoDetailView.swift", "isPlayerFullscreen"),
            ("iosApp/Player/LocalVideoPlayerView.swift", "isFullscreen"),
        ):
            with self.subTest(path=path):
                page = source(path)
                self.assertIn(f".task(id: {state})", page)
                self.assertIn(f"guard !Task.isCancelled, {state} == newValue", page)
                self.assertNotIn("DispatchQueue.main.asyncAfter", page)
                cleanup = page[page.index(".onDisappear {"):page.index(".onDisappear {") + 550]
                self.assertIn("if ownsFullscreenOrientation", cleanup)
                self.assertIn("unlockAfterFullscreen()", cleanup)

    def test_failed_image_request_triggers_retry_after_placeholder_was_mounted(self):
        image = source("iosApp/Core/UI/CachedRemoteImage.swift")
        self.assertIn(".task(id: state.error != nil)", image)
        self.assertIn("guard !Task.isCancelled", image)
        self.assertIn("retryAttempt < Self.retryDelays.count", image)

    def test_old_source_progress_and_finish_callbacks_are_ignored(self):
        view = source("iosApp/Player/KSPlayerView.swift")
        callbacks = view[view.index(".onPlay { current, total in"):view.index(".onStateChanged { layer, state in")]
        self.assertEqual(callbacks.count("guard URL(string: activeSource?.url ?? \"\") == url else { return }"), 2)
        self.assertIn("handlePlaybackProgress(current: current, total: total)", callbacks)
        self.assertIn("handlePlaybackFinished(error: error)", callbacks)

    def test_live_toggle_uses_manual_intent_and_cleans_up_deferred_startup(self):
        view = source("iosApp/Player/KSPlayerView.swift")
        toggle = view[view.index("private func togglePlayPause()"):view.index("private func startBoost()")]
        self.assertIn("playbackState.requestPlayback(!wasPlaying, layer: coordinator.playerLayer)", toggle)
        self.assertNotIn("guard let layer", toggle)
        self.assertIn("playbackState.cancelPendingPlayback()", view)
        workflow = source(".github/workflows/ios-app-build.yml")
        self.assertIn("tests/player-interactions/playback-state.swift", workflow)
        self.assertIn("iosApp/Player/KSPlayerPlaybackStateCoordinator.swift", workflow)

    def test_seeking_does_not_force_paused_playback_to_resume(self):
        view = source("iosApp/Player/KSPlayerView.swift")
        commit = view[view.index("private func commitSeek("):view.index("private func handlePlayerState(")]
        self.assertIn("seek(time: target, autoPlay: playbackState.isPlaying)", commit)
        self.assertNotIn("coordinator.seek(time:", commit)

    def test_auto_hide_respects_pause_lock_slider_and_open_menus(self):
        view = source("iosApp/Player/KSPlayerView.swift")
        hide = view[view.index("private func scheduleAutoHide()"):]
        self.assertIn("guard showsControls, playbackState.isPlaying, !isPlaybackLocked", hide)
        self.assertIn("!isSliderEditing, activeControlMenu == nil", hide)
        self.assertIn(".onValueChange(of: playbackState.isPlaying)", view)

    def test_popup_outside_tap_dismisses_before_toggling_video_controls(self):
        controls = source("iosApp/Player/KSPlayerControlsOverlay.swift")
        self.assertIn("@Binding var activePopupMenu: String?", controls)
        self.assertIn(".onTapGesture { dismissPopupMenu() }", controls)
        self.assertIn("activePopupMenu: $activeControlMenu", source("iosApp/Player/KSPlayerView.swift"))

    def test_progress_slider_retains_tap_seek_and_shared_commit_path(self):
        controls = source("iosApp/Player/KSPlayerControlsOverlay.swift")
        slider = controls[controls.index("private struct KSPlayerBufferedSlider:"):]
        self.assertIn("SpatialTapGesture()", slider)
        self.assertIn(".highPriorityGesture(", slider)
        self.assertIn("guard allowsTapSeeking, sliderWidth > 0", slider)
        self.assertIn("value = range.lowerBound", slider)
        self.assertIn("onEditingChanged(false)", slider)
        self.assertIn("onSeekCommit(sliderValue)", controls)
        view = source("iosApp/Player/KSPlayerView.swift")
        self.assertIn("onSeekCommit: commitSeek", view)

    def test_seek_guard_waits_for_consecutive_confirmation_and_times_out(self):
        support = source("iosApp/Player/KSPlayerInteractionSupport.swift")
        view = source("iosApp/Player/KSPlayerView.swift")
        self.assertIn("requiredConfirmations: Int = 2", support)
        self.assertIn("pendingSeek.shouldIgnoreProgress(boundedCurrent)", view)
        self.assertIn("pendingSeek.generation == generation", view)
        self.assertIn("2_500_000_000", view)

    def test_gesture_classifier_is_used_by_live_player(self):
        support = source("iosApp/Player/KSPlayerInteractionSupport.swift")
        view = source("iosApp/Player/KSPlayerView.swift")
        self.assertIn("gestureSlop: CGFloat = 12", support)
        self.assertIn("KSPlayerGestureClassifier.decision(translationX: dx, translationY: dy)", view)
        self.assertIn("swipeOriginTranslation", view)

    def test_all_transient_playback_feedback_uses_the_top_slot(self):
        view = source("iosApp/Player/KSPlayerView.swift")
        layer = view[view.index("private var topFeedbackLayer:"):view.index("// MARK: - Network speed sampling")]
        for text in (
            "KSPlayerSeekHUD", "KSPlayerValueHUD", "physicalVolumeHUD",
            "playbackActionFeedback", "boostHint", "KSPlayerQualityNotice", "loadingHUD",
        ):
            with self.subTest(feedback=text):
                self.assertIn(text, layer)
        self.assertIn(".padding(.top, isFullscreen ? 48 : statusBarInset + 58)", layer)

    def test_pinch_does_not_leave_tap_suppression_stuck(self):
        gesture = source("iosApp/Player/KSPlayerGestureModifier.swift")
        self.assertIn("consumeTapEligibility()", gesture)
        self.assertIn("movementExceededTapSlop = true", gesture)
        self.assertIn("onPinchEnded(value)", gesture)
        self.assertIn("movementExceededTapSlop = false", gesture)

    def test_volume_step_is_explicitly_best_effort_over_observed_system_changes(self):
        support = source("iosApp/Player/KSPlayerInteractionSupport.swift")
        view = source("iosApp/Player/KSPlayerView.swift")
        controller = source("iosApp/Core/System/SystemVolumeController.swift")
        self.assertIn("static let defaultStep: Float = 0.05", support)
        self.assertIn("AVAudioSession.sharedInstance().outputVolume", controller)
        self.assertIn("player output-volume change normalized", view)
        self.assertIn("routeChangeNotification", source("iosApp/Player/KSPlayerLifecycleModifier.swift"))
        self.assertIn("handleAudioRouteChanged", view)

    def test_initial_volume_observation_does_not_emit_a_false_hud_event(self):
        lifecycle = source("iosApp/Player/KSPlayerLifecycleModifier.swift")
        self.assertIn(".onValueChange(of: volumeObserver.changeTick)", lifecycle)
        self.assertNotIn(".onReceive(volumeObserver.$changeTick)", lifecycle)


if __name__ == "__main__":
    unittest.main()
