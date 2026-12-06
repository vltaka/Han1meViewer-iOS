import Han1meShared
import KSPlayer
import SwiftUI

struct KSPlayerControlsOverlay: View {
    let title: String
    let playbackSources: [VideoPlaybackSourceRow]
    let activeSource: VideoPlaybackSourceRow?
    @ObservedObject var coordinator: KSVideoPlayer.Coordinator
    @Binding var isFullscreen: Bool
    @Binding var isPlaybackLocked: Bool
    let isPlaying: Bool
    @Binding var sliderValue: TimeInterval
    @Binding var isSliderEditing: Bool
    let bufferedFraction: Double
    let allowsTapSeeking: Bool
    @Binding var savedPlaybackRate: Float
    @Binding var displayMode: KSPlayerDisplayMode
    let controlScale: CGFloat
    let transportScale: CGFloat
    let lockPosition: KSPlayerLockPosition
    let transportPosition: KSPlayerTransportPosition
    let showsSkipButtons: Bool
    let seekSeconds: Int
    let speedText: String?
    let isCapturing: Bool
    let hasEpisodes: Bool
    let onBack: () -> Void
    let onTogglePlayPause: () -> Void
    let onSkip: (TimeInterval) -> Void
    let onCapture: () -> Void
    let onOpenEpisodes: () -> Void
    let onSelectSource: (VideoPlaybackSourceRow) -> Void
    let onSeekCommit: (TimeInterval) -> Void
    let onCancelAutoHide: () -> Void
    let onScheduleAutoHide: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playerStatusBarInset) private var statusBarInset
    @Binding var activePopupMenu: String?

    var body: some View {
        GeometryReader { proxy in
            let horizontalInset: CGFloat = isFullscreen ? max(16, max(proxy.safeAreaInsets.leading, proxy.safeAreaInsets.trailing)) : 16
            let topInset: CGFloat = isFullscreen ? max(5, proxy.safeAreaInsets.top) : max(4, statusBarInset + 4)
            let lockBottomInset = max(14, proxy.safeAreaInsets.bottom)
            let controlsBottomInset = isFullscreen ? lockBottomInset : max(10, proxy.safeAreaInsets.bottom)
            let displayMenuHeight = max(44, proxy.size.height - topInset - (isFullscreen ? 22 : 0) - max(44, 44 * controlScale) - 8)
            ZStack {
                if activePopupMenu != nil {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { dismissPopupMenu() }
                }
                VStack(spacing: 0) {
                    VStack(spacing: isFullscreen ? 2 : 7) {
                        if isFullscreen {
                            fullscreenInfoRow(availableWidth: proxy.size.width - 2 * horizontalInset)
                        }
                        topBar(compact: proxy.size.width - 2 * horizontalInset < 520, menuMaxHeight: displayMenuHeight)
                    }
                    .zIndex(activePopupMenu == "display-mode" ? 6 : 1)
                    if activePopupMenu == nil && transportPosition == .center {
                        centerControls(scale: transportScale)
                            .padding(.horizontal, lockPosition == .bottomLeft ? 0 : max(44, 44 * controlScale) + 8)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .padding(.vertical, 6)
                    } else {
                        Spacer(minLength: 12)
                    }
                    bottomControls(
                        availableWidth: proxy.size.width - 2 * horizontalInset,
                        availableHeight: proxy.size.height - controlsBottomInset - topInset,
                        includeTransportControls: transportPosition == .bottom
                    ).zIndex(2)
                }
                .padding(.horizontal, horizontalInset)
                .padding(.top, topInset)
                .padding(.bottom, controlsBottomInset)
                .foregroundStyle(.white)
                .zIndex(1)

                if activePopupMenu == nil {
                    KSPlayerPositionedLockButton(
                        position: lockPosition, isLocked: isPlaybackLocked, scale: controlScale,
                        horizontalInset: horizontalInset, bottomInset: lockBottomInset
                    ) {
                        isPlaybackLocked.toggle()
                        if isPlaybackLocked { onCancelAutoHide() } else { onScheduleAutoHide() }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.86), value: activePopupMenu)
    }

    private func centerControls(scale: CGFloat) -> some View {
        HStack(spacing: (isFullscreen ? 20 : 12) * scale) {
            if showsSkipButtons { skipButton(backward: true, scale: scale) }
            Button {
                onTogglePlayPause()
                onScheduleAutoHide()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 22 * scale, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: max(44, 56 * scale), height: max(44, 56 * scale))
                    .contentShape(Rectangle())
                    .shadow(color: .black.opacity(0.7), radius: 2, x: 0, y: 1)
            }
            .buttonStyle(KSPlayerGlassButtonStyle())
            .accessibilityLabel(isPlaying ? "暂停" : "播放")
            .accessibilityHint("切换视频播放状态")
            if showsSkipButtons { skipButton(backward: false, scale: scale) }
        }
    }

    private func skipButton(backward: Bool, scale: CGFloat) -> some View {
        Button {
            onSkip(TimeInterval(backward ? -seekSeconds : seekSeconds))
            onScheduleAutoHide()
        } label: {
            VStack(spacing: scale) {
                Image(systemName: backward ? "gobackward" : "goforward")
                    .font(.system(size: 22 * scale, weight: .semibold))
                Text("\(seekSeconds) 秒")
                    .font(.system(size: 9 * scale, weight: .semibold, design: .monospaced))
            }
            .foregroundStyle(.white)
            .frame(width: max(44, 44 * scale), height: max(44, 44 * scale))
            .contentShape(Rectangle())
            .shadow(color: .black.opacity(0.7), radius: 2, x: 0, y: 1)
        }
        .buttonStyle(KSPlayerGlassButtonStyle())
        .accessibilityLabel("\(backward ? "快退" : "快进") \(seekSeconds) 秒")
    }

    private func fullscreenInfoRow(availableWidth: CGFloat) -> some View {
        let sideReserve = min(200 * controlScale, max(0, (availableWidth - 80 * controlScale) / 2))
        return ZStack {
            KSPlayerFullscreenStatusBar(speedText: speedText, scale: controlScale)
                .frame(maxWidth: .infinity, alignment: .leading)
            titleLabel
                .padding(.horizontal, sideReserve)
                .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(height: 20)
    }

    @ViewBuilder
    private func topBar(compact: Bool, menuMaxHeight: CGFloat) -> some View {
        if isFullscreen {
            HStack(spacing: 8) { backButton; Spacer(minLength: 4); topActions(menuMaxHeight: menuMaxHeight) }
        } else if compact {
            VStack(spacing: 0) {
                titleLabel.frame(maxWidth: .infinity).frame(height: 20).padding(.horizontal, 12 * controlScale)
                HStack(spacing: 8) { backButton; Spacer(minLength: 4); topActions(menuMaxHeight: menuMaxHeight) }
            }
        } else {
            ZStack {
                titleLabel.padding(.horizontal, 154 * controlScale).frame(maxWidth: .infinity)
                HStack(spacing: 8) { backButton; Spacer(minLength: 4); topActions(menuMaxHeight: menuMaxHeight) }
            }
        }
    }

    private var titleLabel: some View {
        Text(title)
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .truncationMode(.tail)
            .shadow(color: .black.opacity(0.85), radius: 3, x: 0, y: 1)
    }

    private var backButton: some View {
        KSPlayerIconButton(systemImage: "chevron.left", label: isFullscreen ? "退出全屏" : "返回", scale: controlScale) {
            dismissPopupMenu()
            if isFullscreen {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { isFullscreen = false }
            } else { onBack() }
        }
    }

    private func topActions(menuMaxHeight: CGFloat) -> some View {
        HStack(spacing: 8) {
            KSPlayerIconButton(systemImage: "camera", label: isCapturing ? "正在截取画面" : "截取视频画面", scale: controlScale) {
                dismissPopupMenu()
                onCapture()
            }
            .disabled(isCapturing)
            .opacity(isCapturing ? 0.5 : 1)
            KSPlayerIconButton(
                systemImage: coordinator.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                label: coordinator.isMuted ? "取消静音" : "静音",
                scale: controlScale
            ) {
                dismissPopupMenu()
                coordinator.isMuted.toggle()
            }
            displayModeMenu(maxHeight: menuMaxHeight)
        }
    }

    private func displayModeMenu(maxHeight: CGFloat) -> some View {
        Button {
            if activePopupMenu == "display-mode" {
                dismissPopupMenu()
            } else {
                activePopupMenu = "display-mode"
                onCancelAutoHide()
            }
        } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
                .font(.system(size: 12 * controlScale, weight: .semibold))
                .frame(width: 25 * controlScale, height: 25 * controlScale)
                .overlay(Circle().stroke(.white, lineWidth: 1.25 * controlScale))
                .frame(width: max(44, 44 * controlScale), height: max(44, 44 * controlScale))
                .foregroundStyle(.white)
                .contentShape(Rectangle())
                .shadow(color: .black.opacity(0.7), radius: 2, x: 0, y: 1)
        }
        .buttonStyle(KSPlayerGlassButtonStyle())
        .accessibilityLabel("画面比例")
        .accessibilityValue(displayMode.title)
        .overlay(alignment: .topTrailing) {
            if activePopupMenu == "display-mode" {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(KSPlayerDisplayMode.allCases) { mode in
                            Button {
                                displayMode = mode
                                dismissPopupMenu()
                            } label: {
                                HStack {
                                    Text(mode.title)
                                    Spacer(minLength: 12)
                                    if mode == displayMode { Image(systemName: "checkmark") }
                                }
                                .font(.system(size: 13 * controlScale, weight: mode == displayMode ? .semibold : .regular))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12 * controlScale)
                                .frame(height: 34 * controlScale)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityAddTraits(mode == displayMode ? .isSelected : [])
                        }
                    }
                    .padding(6)
                }
                .frame(width: 162 * controlScale, height: min((isFullscreen ? 286 : 156) * controlScale, maxHeight))
                .ksPlayerLiquidGlass(in: RoundedRectangle(cornerRadius: 14 * controlScale, style: .continuous))
                .padding(.top, max(44, 44 * controlScale) + 4 * controlScale)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
            }
        }
        .zIndex(6)
    }

    private func bottomControls(
        availableWidth: CGFloat,
        availableHeight: CGFloat,
        includeTransportControls: Bool
    ) -> some View {
        // The bottom transport controls share the existing action row. On
        // narrow viewports, less-frequent actions move into one compact menu
        // so the play/seek buttons remain visible without creating another row.
        let lockWidth: CGFloat = lockPosition == .bottomLeft ? max(44, 44 * controlScale) : 0
        let scale = controlScale
        let useCompactOptions = includeTransportControls && availableWidth < 560
        let menuMaxHeight = max(44, availableHeight - max(44, 44 * scale) - 6 * scale)
        let componentActions = HStack(spacing: includeTransportControls ? 6 * scale : 10 * scale) {
            Spacer(minLength: lockWidth)
            Spacer(minLength: includeTransportControls ? 8 * scale : 0)
            if useCompactOptions {
                compactPlaybackOptionsMenu(scale: scale, maxHeight: menuMaxHeight)
            } else {
                playbackRateMenu(scale: scale, maxHeight: menuMaxHeight)
                if playbackSources.count > 1 { qualityMenu(scale: scale, maxHeight: menuMaxHeight) }
                if hasEpisodes {
                    KSPlayerIconButton(systemImage: "list.bullet.rectangle", label: "选集", scale: scale) {
                        dismissPopupMenu()
                        onOpenEpisodes()
                    }
                }
                KSPlayerIconButton(
                    systemImage: isFullscreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right",
                    label: isFullscreen ? "退出全屏" : "全屏",
                    scale: scale
                ) {
                    dismissPopupMenu()
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { isFullscreen.toggle() }
                    onScheduleAutoHide()
                }
            }
        }
        return VStack(spacing: isFullscreen ? 7 * scale : 5 * scale) {
            progressRow(scale: scale)
            if includeTransportControls {
                ZStack {
                    componentActions.frame(maxWidth: .infinity)
                    centerControls(scale: transportScale)
                        .frame(maxWidth: .infinity)
                }
            } else {
                componentActions
            }
        }
    }

    private func compactPlaybackOptionsMenu(scale: CGFloat, maxHeight: CGFloat) -> some View {
        var items = KSPlayerDisplayFormatter.playbackRates.map { rate in
            KSPlayerPopupMenuItem(id: "rate:\(rate)", title: KSPlayerDisplayFormatter.rate(rate))
        }
        if playbackSources.count > 1 {
            items += playbackSources.map { source in
                KSPlayerPopupMenuItem(id: "source:\(source.id)", title: "画质 · \(source.label)")
            }
        }
        if hasEpisodes {
            items.append(KSPlayerPopupMenuItem(id: "episodes", title: "选集"))
        }
        items.append(KSPlayerPopupMenuItem(id: "fullscreen", title: isFullscreen ? "退出全屏" : "全屏"))
        return KSPlayerAnchoredMenuButton(
            menuID: "playback-options",
            title: "更多",
            accessibilityLabel: "更多播放选项",
            items: items,
            selectedID: "rate:\(coordinator.playbackRate)",
            activeMenu: $activePopupMenu,
            scale: scale,
            maxHeight: maxHeight,
            onOpen: onCancelAutoHide,
            onDismiss: onScheduleAutoHide
        ) { selectedID in
            if selectedID.hasPrefix("rate:"),
               let rate = Float(String(selectedID.dropFirst("rate:".count))) {
                coordinator.playbackRate = rate
                savedPlaybackRate = rate
            } else if selectedID.hasPrefix("source:") {
                let sourceID = String(selectedID.dropFirst("source:".count))
                if let source = playbackSources.first(where: { $0.id == sourceID }) {
                    onSelectSource(source)
                }
            } else if selectedID == "episodes" {
                onOpenEpisodes()
            } else if selectedID == "fullscreen" {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { isFullscreen.toggle() }
            }
        }
    }

    private func progressRow(scale: CGFloat) -> some View {
        let total = max(TimeInterval(coordinator.timemodel.totalTime), 1)
        return HStack(alignment: .center, spacing: 10 * scale) {
            Text(KSPlayerDisplayFormatter.time(sliderValue))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
                .frame(minWidth: 38 * scale, alignment: .leading)
            KSPlayerBufferedSlider(
                value: $sliderValue,
                range: 0...total,
                bufferedFraction: bufferedFraction,
                allowsTapSeeking: allowsTapSeeking,
                scale: scale,
                onEditingChanged: { editing in
                    AppLogger.log(
                        "player gesture src=slider edit=\(editing) wasedit=\(isSliderEditing) preview=\(sliderValue) " +
                        KSPlayerPlaybackDiagnostics.snapshot(coordinator.playerLayer?.player)
                    )
                    dismissPopupMenu()
                    if editing {
                        isSliderEditing = true
                        onCancelAutoHide()
                    } else {
                        isSliderEditing = false
                        onSeekCommit(sliderValue)
                        onScheduleAutoHide()
                    }
                }
            )
            .frame(maxWidth: .infinity)
            .frame(height: 28 * scale)
            Text(KSPlayerDisplayFormatter.time(TimeInterval(coordinator.timemodel.totalTime)))
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
                .frame(minWidth: 38 * scale, alignment: .trailing)
        }
        .font(.system(size: 11 * scale, weight: .semibold, design: .monospaced))
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.9), radius: 3, x: 0, y: 1)
        .accessibilityElement(children: .contain)
    }

    private func playbackRateMenu(scale: CGFloat, maxHeight: CGFloat) -> some View {
        let rates = KSPlayerDisplayFormatter.playbackRates
        return KSPlayerAnchoredMenuButton(
            menuID: "playback-rate",
            title: KSPlayerDisplayFormatter.rate(coordinator.playbackRate),
            accessibilityLabel: "播放速度",
            items: rates.map { rate in
                KSPlayerPopupMenuItem(id: String(rate), title: KSPlayerDisplayFormatter.rate(rate))
            },
            selectedID: String(coordinator.playbackRate),
            activeMenu: $activePopupMenu,
            scale: scale,
            maxHeight: maxHeight,
            onOpen: onCancelAutoHide,
            onDismiss: onScheduleAutoHide
        ) { selectedID in
            guard let rate = Float(selectedID) else { return }
            coordinator.playbackRate = rate
            savedPlaybackRate = rate
        }
    }

    private func qualityMenu(scale: CGFloat, maxHeight: CGFloat) -> some View {
        KSPlayerAnchoredMenuButton(
            menuID: "playback-quality",
            title: activeSource?.label ?? "画质",
            accessibilityLabel: "画质",
            items: playbackSources.map { source in
                KSPlayerPopupMenuItem(id: source.id, title: source.label)
            },
            selectedID: activeSource?.id,
            activeMenu: $activePopupMenu,
            scale: scale,
            maxHeight: maxHeight,
            onOpen: onCancelAutoHide,
            onDismiss: onScheduleAutoHide
        ) { selectedID in
            guard let source = playbackSources.first(where: { $0.id == selectedID }) else { return }
            onSelectSource(source)
        }
    }

    private func dismissPopupMenu() {
        guard activePopupMenu != nil else { return }
        activePopupMenu = nil
        onScheduleAutoHide()
    }
}

private struct KSPlayerPopupMenuItem: Identifiable {
    let id: String
    let title: String
}

/// A compact player menu whose placement is deterministic: it is anchored to
/// its trigger and drawn above it, rather than relying on the system Menu's
/// adaptive placement (which may open below the control).
private struct KSPlayerAnchoredMenuButton: View {
    let menuID: String
    let title: String
    let accessibilityLabel: String
    let items: [KSPlayerPopupMenuItem]
    let selectedID: String?
    @Binding var activeMenu: String?
    let scale: CGFloat
    let maxHeight: CGFloat
    let onOpen: () -> Void
    let onDismiss: () -> Void
    let onSelect: (String) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var isPresented: Bool { activeMenu == menuID }

    var body: some View {
        Button {
            if isPresented {
                activeMenu = nil
                onDismiss()
            } else {
                activeMenu = menuID
                onOpen()
            }
        } label: {
            HStack(spacing: 6 * scale) {
                Text(title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: isPresented ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10 * scale, weight: .bold))
            }
            .font(.system(size: 12 * scale, weight: .semibold, design: .monospaced))
            .foregroundStyle(.white)
            .padding(.horizontal, 10 * scale)
            .frame(width: 72 * scale, height: max(44, 44 * scale))
            .contentShape(Rectangle())
            .shadow(color: .black.opacity(0.7), radius: 2, x: 0, y: 1)
        }
        .buttonStyle(KSPlayerGlassButtonStyle())
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(title)
        .accessibilityHint(isPresented ? "关闭菜单" : "在此按钮上方打开选项")
        .overlay(alignment: .bottomTrailing) {
            if isPresented {
                popupMenu
                    .padding(.bottom, max(44, 44 * scale) + 6 * scale)
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .opacity.combined(with: .scale(scale: 0.96, anchor: .bottom))
                    )
                    .zIndex(5)
            }
        }
        .zIndex(isPresented ? 5 : 0)
    }

    private var popupMenu: some View {
        ScrollView {
            VStack(spacing: 3 * scale) {
                ForEach(items) { item in
                    Button {
                        activeMenu = nil
                        onSelect(item.id)
                        onDismiss()
                    } label: {
                        HStack(spacing: 12 * scale) {
                            Text(item.title)
                                .lineLimit(1)
                            Spacer(minLength: 12 * scale)
                            if item.id == selectedID {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 12 * scale, weight: .bold))
                            }
                        }
                        .font(.system(size: 13 * scale, weight: item.id == selectedID ? .semibold : .regular))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10 * scale)
                        .frame(maxWidth: .infinity, minHeight: 34 * scale, alignment: .leading)
                        .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(item.id == selectedID ? .isSelected : [])
                }
            }
            .padding(6 * scale)
        }
        .frame(width: 162 * scale, height: min((CGFloat(items.count) * 37 + 9) * scale, 220 * scale, maxHeight))
        .ksPlayerLiquidGlass(in: RoundedRectangle(cornerRadius: 14 * scale, style: .continuous))
    }
}

private struct KSPlayerBufferedSlider: View {
    @Binding var value: TimeInterval
    let range: ClosedRange<TimeInterval>
    let bufferedFraction: Double
    let allowsTapSeeking: Bool
    let scale: CGFloat
    let onEditingChanged: (Bool) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Slider(value: $value, in: range) { editing in
            isEditing = editing
            onEditingChanged(editing)
        }
        .tint(.white)
        .overlay {
            GeometryReader { proxy in
                let span = max(range.upperBound - range.lowerBound, 1)
                let played = min(max((value - range.lowerBound) / span, 0), 1)
                let buffered = min(max(bufferedFraction, played), 1)
                let horizontalInset: CGFloat = 10
                let trackWidth = max(proxy.size.width - horizontalInset * 2, 0)
                Capsule()
                    .fill(.white.opacity(0.54))
                    .frame(width: trackWidth * CGFloat(buffered - played), height: 3 * scale)
                    .offset(x: horizontalInset + trackWidth * CGFloat(played), y: (proxy.size.height - 3 * scale) / 2)
            }
            .allowsHitTesting(false)
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { sliderWidth = proxy.size.width }
                    .onValueChange(of: proxy.size.width) { sliderWidth = $0 }
            }
        }
        .highPriorityGesture(
            SpatialTapGesture()
                .onEnded { tap in
                    guard allowsTapSeeking, sliderWidth > 0 else { return }
                    let horizontalInset: CGFloat = 10
                    let usableWidth = max(sliderWidth - horizontalInset * 2, 1)
                    let fraction = min(max((tap.location.x - horizontalInset) / usableWidth, 0), 1)
                    value = range.lowerBound
                        + TimeInterval(fraction) * (range.upperBound - range.lowerBound)
                    AppLogger.log("player gesture src=slider-tap preview=\(value)")
                    onEditingChanged(false)
                }
        )
        .scaleEffect(isEditing ? 1.015 : 1)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: isEditing)
        .accessibilityLabel(Text("播放进度"))
        .accessibilityValue(Text("\(KSPlayerDisplayFormatter.time(value)) / \(KSPlayerDisplayFormatter.time(range.upperBound))"))
        .accessibilityHint(allowsTapSeeking ? "点按或拖动调整播放进度" : "拖动调整播放进度")
    }

    @State private var isEditing = false
    @State private var sliderWidth: CGFloat = 0
}
