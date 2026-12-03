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
    let onBack: () -> Void
    let onTogglePlayPause: () -> Void
    let onSelectSource: (VideoPlaybackSourceRow) -> Void
    let onSeekCommit: (TimeInterval) -> Void
    let onCancelAutoHide: () -> Void
    let onScheduleAutoHide: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var activePopupMenu: String?

    var body: some View {
        ZStack {
            controlContrastGradient

            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 12)
                bottomControls
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 14)
            .foregroundStyle(.white)

            Button {
                dismissPopupMenu()
                onTogglePlayPause()
                onScheduleAutoHide()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 27, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 68, height: 68)
                    .background(Color.black.opacity(0.58), in: Circle())
                    .overlay { Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1) }
                    .shadow(color: .black.opacity(0.34), radius: 14, x: 0, y: 5)
            }
            .buttonStyle(KSPlayerGlassButtonStyle())
            .accessibilityLabel(isPlaying ? "暂停" : "播放")
            .accessibilityHint("切换视频播放状态")
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: activePopupMenu)
    }

    /// Subtle edge shading keeps white controls legible without a full-width
    /// capsule or a slab of material behind the whole control group.
    private var controlContrastGradient: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [.black.opacity(0.55), .black.opacity(0.18), .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 112)
            Spacer(minLength: 0)
            LinearGradient(
                colors: [.clear, .black.opacity(0.28), .black.opacity(0.68)],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 160)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            KSPlayerIconButton(systemImage: "chevron.left", label: isFullscreen ? "退出全屏" : "返回") {
                dismissPopupMenu()
                if isFullscreen {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { isFullscreen = false }
                } else {
                    onBack()
                }
            }

            Text(title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .truncationMode(.tail)
                .shadow(color: .black.opacity(0.85), radius: 3, x: 0, y: 1)

            Spacer(minLength: 8)

            KSPlayerIconButton(
                systemImage: coordinator.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                label: coordinator.isMuted ? "取消静音" : "静音"
            ) {
                dismissPopupMenu()
                coordinator.isMuted.toggle()
            }

            KSPlayerIconButton(
                systemImage: coordinator.isScaleAspectFill
                    ? "rectangle.arrowtriangle.2.inward"
                    : "rectangle.arrowtriangle.2.outward",
                label: coordinator.isScaleAspectFill ? "适配" : "填充"
            ) {
                dismissPopupMenu()
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                    coordinator.isScaleAspectFill.toggle()
                }
            }
        }
    }

    private var bottomControls: some View {
        VStack(spacing: 7) {
            progressRow

            HStack(spacing: 10) {
                KSPlayerIconButton(
                    systemImage: isPlaybackLocked ? "lock.fill" : "lock.open",
                    label: isPlaybackLocked ? "解锁播放控制" : "锁定播放控制"
                ) {
                    dismissPopupMenu()
                    isPlaybackLocked.toggle()
                    if isPlaybackLocked {
                        onCancelAutoHide()
                    } else {
                        onScheduleAutoHide()
                    }
                }

                Spacer(minLength: 10)

                playbackRateMenu
                if playbackSources.count > 1 { qualityMenu }

                KSPlayerIconButton(
                    systemImage: isFullscreen
                        ? "arrow.down.right.and.arrow.up.left"
                        : "arrow.up.left.and.arrow.down.right",
                    label: isFullscreen ? "退出全屏" : "全屏"
                ) {
                    dismissPopupMenu()
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                        isFullscreen.toggle()
                    }
                    onScheduleAutoHide()
                }
            }
        }
    }

    private var progressRow: some View {
        let total = max(TimeInterval(coordinator.timemodel.totalTime), 1)
        return HStack(spacing: 10) {
            Text(KSPlayerDisplayFormatter.time(sliderValue))
                .frame(minWidth: 38, alignment: .leading)
            KSPlayerBufferedSlider(
                value: $sliderValue,
                range: 0...total,
                bufferedFraction: bufferedFraction,
                allowsTapSeeking: allowsTapSeeking,
                onEditingChanged: { editing in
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
            .frame(height: 28)
            Text(KSPlayerDisplayFormatter.time(TimeInterval(coordinator.timemodel.totalTime)))
                .frame(minWidth: 38, alignment: .trailing)
        }
        .font(.caption2.monospacedDigit().weight(.semibold))
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.9), radius: 3, x: 0, y: 1)
        .accessibilityElement(children: .contain)
    }

    private var playbackRateMenu: some View {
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
            onOpen: onCancelAutoHide,
            onDismiss: onScheduleAutoHide
        ) { selectedID in
            guard let rate = Float(selectedID) else { return }
            coordinator.playbackRate = rate
            savedPlaybackRate = rate
        }
    }

    private var qualityMenu: some View {
        KSPlayerAnchoredMenuButton(
            menuID: "playback-quality",
            title: activeSource?.label ?? "画质",
            accessibilityLabel: "画质",
            items: playbackSources.map { source in
                KSPlayerPopupMenuItem(id: source.id, title: source.label)
            },
            selectedID: activeSource?.id,
            activeMenu: $activePopupMenu,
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
            HStack(spacing: 6) {
                Text(title)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                Image(systemName: isPresented ? "chevron.up" : "chevron.down")
                    .font(.system(size: 10, weight: .bold))
            }
            .font(.caption.weight(.semibold).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.horizontal, 13)
            .frame(minWidth: 54, minHeight: 42)
            .background(Color.black.opacity(0.68), in: Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 1) }
            .contentShape(Capsule())
        }
        .buttonStyle(KSPlayerGlassButtonStyle())
        .accessibilityLabel(accessibilityLabel)
        .accessibilityValue(title)
        .accessibilityHint(isPresented ? "关闭菜单" : "在此按钮上方打开选项")
        .overlay(alignment: .bottomTrailing) {
            if isPresented {
                popupMenu
                    .padding(.bottom, 50)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    .zIndex(5)
            }
        }
        .zIndex(isPresented ? 5 : 0)
    }

    private var popupMenu: some View {
        VStack(spacing: 3) {
            ForEach(items) { item in
                Button {
                    activeMenu = nil
                    onSelect(item.id)
                    onDismiss()
                } label: {
                    HStack(spacing: 12) {
                        Text(item.title)
                            .lineLimit(1)
                        Spacer(minLength: 12)
                        if item.id == selectedID {
                            Image(systemName: "checkmark")
                                .font(.caption.weight(.bold))
                        }
                    }
                    .font(.subheadline.weight(item.id == selectedID ? .semibold : .regular))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .background {
                        if item.id == selectedID {
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(.white.opacity(0.12))
                        }
                    }
                    .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item.id == selectedID ? .isSelected : [])
            }
        }
        .padding(7)
        .frame(minWidth: 154, maxWidth: 212)
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.92))
                .overlay {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(.white.opacity(0.18), lineWidth: 1)
                }
                .shadow(color: .black.opacity(0.45), radius: 16, x: 0, y: 6)
        }
    }
}

private struct KSPlayerBufferedSlider: View {
    @Binding var value: TimeInterval
    let range: ClosedRange<TimeInterval>
    let bufferedFraction: Double
    let allowsTapSeeking: Bool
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
                    .frame(width: trackWidth * CGFloat(buffered - played), height: 3)
                    .offset(x: horizontalInset + trackWidth * CGFloat(played), y: (proxy.size.height - 3) / 2)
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
