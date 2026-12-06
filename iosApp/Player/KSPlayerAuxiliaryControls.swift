import SwiftUI
import UIKit

struct KSPlayerPositionedLockButton: View {
    let position: KSPlayerLockPosition
    let isLocked: Bool
    var scale: CGFloat = 1
    var horizontalInset: CGFloat = 16
    var bottomInset: CGFloat = 14
    let action: () -> Void

    var body: some View {
        KSPlayerIconButton(
            systemImage: isLocked ? "lock.fill" : "lock.open",
            label: isLocked ? "解锁播放控制" : "锁定播放控制",
            scale: scale,
            action: action
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .padding(.horizontal, horizontalInset)
        .padding(.bottom, position == .bottomLeft ? bottomInset : 0)
    }

    private var alignment: Alignment {
        switch position {
        case .bottomLeft: return .bottomLeading
        case .centerLeft: return .leading
        case .centerRight: return .trailing
        }
    }
}

/// Battery monitoring is reference-counted and restores the previous device
/// setting when the final fullscreen status bar disappears.
@MainActor
private enum KSPlayerBatteryMonitoring {
    static var owners = 0
    static var wasEnabled = false
    static func acquire() {
        if owners == 0 {
            wasEnabled = UIDevice.current.isBatteryMonitoringEnabled
            UIDevice.current.isBatteryMonitoringEnabled = true
        }
        owners += 1
    }
    static func release() {
        owners = max(0, owners - 1)
        if owners == 0, !wasEnabled { UIDevice.current.isBatteryMonitoringEnabled = false }
    }
}

struct KSPlayerFullscreenStatusBar: View {
    let speedText: String?
    var scale: CGFloat = 1
    @State private var batteryLevel = UIDevice.current.batteryLevel
    @State private var batteryState = UIDevice.current.batteryState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            HStack(spacing: 14 * scale) {
                HStack(spacing: 14 * scale) {
                    Text(context.date, style: .time)
                    Label(speedText ?? "—", systemImage: "arrow.down")
                        .accessibilityLabel("视频下载速度 \(speedText ?? "暂无数据")")
                }
                Spacer(minLength: 8 * scale)
                HStack(spacing: 4 * scale) {
                    Text(batteryLevel >= 0 ? "\(Int((batteryLevel * 100).rounded()))%" : "—")
                    Image(systemName: batteryState == .charging ? "battery.100percent.bolt" : batterySymbol)
                        .fixedSize()
                }
                .environment(\.layoutDirection, .leftToRight)
                .font(.system(size: 12 * scale, weight: .medium, design: .monospaced))
                .padding(.horizontal, 8 * scale)
                .padding(.vertical, 4 * scale)
                .background(.black.opacity(0.58), in: Capsule())
                .layoutPriority(1)
                .accessibilityLabel("电量 \(batteryLevel >= 0 ? String(Int((batteryLevel * 100).rounded())) + "%" : "未知")")
            }
            .font(.system(size: 12 * scale, weight: .medium, design: .monospaced))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .shadow(color: .black.opacity(0.85), radius: 3, x: 0, y: 1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { KSPlayerBatteryMonitoring.acquire(); refreshBattery() }
        .onDisappear { KSPlayerBatteryMonitoring.release() }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryLevelDidChangeNotification)) { _ in refreshBattery() }
        .onReceive(NotificationCenter.default.publisher(for: UIDevice.batteryStateDidChangeNotification)) { _ in refreshBattery() }
    }

    private var batterySymbol: String {
        if batteryLevel < 0 { return "battery.0percent" }
        switch batteryLevel {
        case ..<0.15: return "battery.0percent"
        case ..<0.4: return "battery.25percent"
        case ..<0.65: return "battery.50percent"
        case ..<0.9: return "battery.75percent"
        default: return "battery.100percent"
        }
    }
    private func refreshBattery() {
        batteryLevel = UIDevice.current.batteryLevel
        batteryState = UIDevice.current.batteryState
    }
}

struct KSPlayerEpisodesDrawer: View {
    @Environment(\.playerStatusBarInset) private var statusBarInset
    let title: String
    let videos: [VideoRelatedRow]
    let currentVideoCode: String
    let controlScale: CGFloat
    let onSelect: (String) -> Void
    let onDismiss: () -> Void
    @AppStorage("player_episode_cover_scale") private var storedEpisodeCoverScale = 1.25
    @State private var showsCoverSizePopover = false

    private func episodeCoverScale(range: ClosedRange<Double>) -> Double {
        KSPlayerControlSizing.normalized(
            storedEpisodeCoverScale,
            range: range,
            fallback: 1.25
        )
    }

    private func episodeCoverScaleBinding(range: ClosedRange<Double>) -> Binding<Double> {
        Binding(
            get: { episodeCoverScale(range: range) },
            set: {
                storedEpisodeCoverScale = KSPlayerControlSizing.normalized(
                    $0,
                    range: range,
                    fallback: 1.25
                )
            }
        )
    }

    var body: some View {
        GeometryReader { proxy in
            let drawerWidth = min(370, proxy.size.width * 0.82)
            let controlScale = min(self.controlScale, max(0.75, (drawerWidth - 24) / 180))
            let topInset = max(proxy.safeAreaInsets.top, statusBarInset)
            let coverHeight = proxy.size.height - proxy.safeAreaInsets.bottom
                - max(0, topInset - 12 * controlScale)
            let coverRange = KSPlayerControlSizing.episodeCoverScaleRange(
                width: Double(drawerWidth), height: Double(coverHeight), controlScale: Double(controlScale)
            )
            let coverScale = episodeCoverScale(range: coverRange)
            ZStack(alignment: .trailing) {
                Color.black.opacity(0.22)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onDismiss)
                VStack(spacing: 0) {
                    HStack {
                        Text(title.isEmpty ? "系列影片" : title)
                            .font(.system(size: 17 * controlScale, weight: .semibold))
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        KSPlayerIconButton(
                            systemImage: "slider.horizontal.3",
                            label: "调整选集封面大小",
                            scale: controlScale
                        ) {
                            showsCoverSizePopover = true
                        }
                        .popover(isPresented: $showsCoverSizePopover, arrowEdge: .top) {
                            VStack(alignment: .leading, spacing: 12) {
                                HStack {
                                    Text("选集封面大小")
                                    Spacer()
                                    Text("\(Int((coverScale * 100).rounded()))%")
                                        .monospacedDigit()
                                        .foregroundStyle(.secondary)
                                }
                                Slider(value: episodeCoverScaleBinding(range: coverRange), in: coverRange, step: 0.05)
                                    .accessibilityLabel("选集封面大小")
                                HStack {
                                    Text("较小").font(.caption2).foregroundStyle(.secondary)
                                    Spacer()
                                    Text("较大").font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                            .padding(16)
                            .frame(width: 260)
                        }
                        KSPlayerIconButton(systemImage: "xmark", label: "关闭选集", scale: controlScale, action: onDismiss)
                    }
                    .padding(.horizontal, 14 * controlScale)
                    .padding(.top, max(topInset, 12 * controlScale))
                    Divider().overlay(.white.opacity(0.25))
                    ScrollViewReader { scroll in
                        ScrollView {
                            LazyVStack(spacing: 8) {
                                ForEach(videos) { video in
                                    episodeRow(video, coverScale: coverScale, controlScale: controlScale)
                                        .id(video.videoCode)
                                }
                            }
                            .padding(12)
                        }
                        .onAppear { scroll.scrollTo(currentVideoCode, anchor: .center) }
                    }
                }
                .padding(.bottom, proxy.safeAreaInsets.bottom)
                .frame(width: drawerWidth, height: proxy.size.height)
                .background(.black.opacity(0.82))
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
            }
            .foregroundStyle(.white)
        }
    }

    private func episodeRow(_ video: VideoRelatedRow, coverScale: Double, controlScale: CGFloat) -> some View {
        let selected = video.videoCode == currentVideoCode
        let coverWidth = CGFloat(100 * coverScale)
        let coverHeight = CGFloat(60 * coverScale)
        return Button {
            if selected { onDismiss() } else { onSelect(video.videoCode) }
        } label: {
            HStack(spacing: 10) {
                CachedRemoteImage(urlString: video.coverUrl, resizeWidth: coverWidth)
                    .frame(width: coverWidth, height: coverHeight)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                VStack(alignment: .leading, spacing: 5 * controlScale) {
                    Text(video.title)
                        .font(.system(size: 14 * controlScale, weight: selected ? .semibold : .regular))
                        .lineLimit(2)
                    if selected {
                        Label("正在播放", systemImage: "play.fill")
                            .font(.system(size: 12 * controlScale))
                    } else if let duration = video.duration {
                        Text(duration)
                            .font(.system(size: 12 * controlScale))
                            .foregroundStyle(.white.opacity(0.7))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(8 * controlScale)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.white.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
