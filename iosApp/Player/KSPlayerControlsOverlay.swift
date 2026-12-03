import Han1meShared
import KSPlayer
import SwiftUI

struct KSPlayerControlsOverlay: View {
    let title: String
    let playbackSources: [VideoPlaybackSourceRow]
    let activeSource: VideoPlaybackSourceRow?
    @ObservedObject var coordinator: KSVideoPlayer.Coordinator
    @Binding var isFullscreen: Bool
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

    var body: some View {
        ZStack {
            VStack(spacing: 0) {
                topBar
                Spacer(minLength: 12)
                bottomPanel
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)

            Button {
                onTogglePlayPause()
                onScheduleAutoHide()
            } label: {
                Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                    .font(.system(size: 27, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 72, height: 72)
                    .background(.ultraThinMaterial, in: Circle())
                    .overlay { Circle().strokeBorder(.white.opacity(0.32), lineWidth: 1) }
                    .shadow(color: .black.opacity(0.24), radius: 14, x: 0, y: 5)
            }
            .buttonStyle(KSPlayerGlassButtonStyle())
            .accessibilityLabel(isPlaying ? "暂停" : "播放")
            .accessibilityHint("切换视频播放状态")
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: isPlaying)
    }

    private var topBar: some View {
        HStack(spacing: 8) {
            KSPlayerIconButton(systemImage: "chevron.left", label: isFullscreen ? "退出全屏" : "返回") {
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
                .shadow(color: .black.opacity(0.8), radius: 2, x: 0, y: 1)
                .padding(.leading, 2)
            Spacer(minLength: 8)
            KSPlayerIconButton(
                systemImage: coordinator.isMuted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                label: coordinator.isMuted ? "取消静音" : "静音"
            ) {
                coordinator.isMuted.toggle()
            }
            KSPlayerIconButton(
                systemImage: coordinator.isScaleAspectFill
                    ? "rectangle.arrowtriangle.2.inward"
                    : "rectangle.arrowtriangle.2.outward",
                label: coordinator.isScaleAspectFill ? "适配" : "填充"
            ) {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                    coordinator.isScaleAspectFill.toggle()
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .ksPlayerGlassPanel(cornerRadius: 22)
    }

    private var bottomPanel: some View {
        VStack(spacing: 4) {
            progressRow
            HStack(spacing: 8) {
                KSPlayerIconButton(
                    systemImage: isPlaying ? "pause.fill" : "play.fill",
                    label: isPlaying ? "暂停" : "播放"
                ) {
                    onTogglePlayPause()
                    onScheduleAutoHide()
                }
                Spacer(minLength: 4)
                playbackRateMenu
                if playbackSources.count > 1 { qualityMenu }
                KSPlayerIconButton(
                    systemImage: isFullscreen
                        ? "arrow.down.right.and.arrow.up.left"
                        : "arrow.up.left.and.arrow.down.right",
                    label: isFullscreen ? "退出全屏" : "全屏"
                ) {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                        isFullscreen.toggle()
                    }
                    onScheduleAutoHide()
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .ksPlayerGlassPanel(cornerRadius: 20)
    }

    private var progressRow: some View {
        let total = max(TimeInterval(coordinator.timemodel.totalTime), 1)
        return VStack(spacing: 0) {
            KSPlayerBufferedSlider(
                value: $sliderValue,
                range: 0...total,
                bufferedFraction: bufferedFraction,
                allowsTapSeeking: allowsTapSeeking,
                onEditingChanged: { editing in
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
            .frame(height: 30)
            HStack {
                Text(KSPlayerDisplayFormatter.time(sliderValue))
                Spacer()
                Text(KSPlayerDisplayFormatter.time(TimeInterval(coordinator.timemodel.totalTime)))
            }
            .font(.caption2.monospacedDigit().weight(.medium))
            .foregroundStyle(.white.opacity(0.9))
            .accessibilityElement(children: .combine)
            .accessibilityLabel("播放时间")
        }
    }

    private var playbackRateMenu: some View {
        Menu {
            ForEach(KSPlayerDisplayFormatter.playbackRates, id: \.self) { rate in
                Button {
                    coordinator.playbackRate = rate
                    savedPlaybackRate = rate
                    onScheduleAutoHide()
                } label: {
                    HStack {
                        Text(KSPlayerDisplayFormatter.rate(rate))
                        Spacer()
                        if abs(coordinator.playbackRate - rate) < 0.01 { Image(systemName: "checkmark") }
                    }
                }
            }
        } label: {
            menuLabel(KSPlayerDisplayFormatter.rate(coordinator.playbackRate), label: "播放速度")
        }
        .simultaneousGesture(TapGesture().onEnded { onCancelAutoHide() })
    }

    private var qualityMenu: some View {
        Menu {
            ForEach(playbackSources) { source in
                Button {
                    onSelectSource(source)
                    onScheduleAutoHide()
                } label: {
                    HStack {
                        Text(source.label)
                        Spacer()
                        if activeSource?.id == source.id { Image(systemName: "checkmark") }
                    }
                }
            }
        } label: {
            menuLabel(activeSource?.label ?? "画质", label: "画质")
        }
        .simultaneousGesture(TapGesture().onEnded { onCancelAutoHide() })
    }

    private func menuLabel(_ text: String, label: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.white)
            .lineLimit(1)
            .frame(minWidth: 46, minHeight: 44)
            .padding(.horizontal, 7)
            .background(.ultraThinMaterial, in: Capsule())
            .overlay { Capsule().strokeBorder(.white.opacity(0.22), lineWidth: 1) }
            .contentShape(Capsule())
            .accessibilityLabel(label)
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
                        .fill(.white.opacity(0.48))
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
