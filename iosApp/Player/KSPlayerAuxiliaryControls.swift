import SwiftUI
import UIKit

struct KSPlayerPositionedLockButton: View {
    let position: KSPlayerLockPosition
    let isLocked: Bool
    let action: () -> Void

    var body: some View {
        KSPlayerIconButton(
            systemImage: isLocked ? "lock.fill" : "lock.open",
            label: isLocked ? "解锁播放控制" : "锁定播放控制",
            action: action
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .padding(.horizontal, 16)
        .padding(.bottom, position == .bottomLeft ? 14 : 0)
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
    @State private var batteryLevel = UIDevice.current.batteryLevel
    @State private var batteryState = UIDevice.current.batteryState

    var body: some View {
        TimelineView(.periodic(from: .now, by: 30)) { context in
            HStack(spacing: 14) {
                Text(context.date, style: .time)
                Label(speedText ?? "—", systemImage: "arrow.down")
                    .accessibilityLabel("视频下载速度 \(speedText ?? "暂无数据")")
                HStack(spacing: 4) {
                    Image(systemName: batteryState == .charging ? "battery.100percent.bolt" : batterySymbol)
                    Text(batteryLevel >= 0 ? "\(Int((batteryLevel * 100).rounded()))%" : "—")
                }
                .accessibilityLabel("电量 \(batteryLevel >= 0 ? String(Int((batteryLevel * 100).rounded())) + "%" : "未知")")
            }
            .font(.caption.monospacedDigit().weight(.medium))
            .foregroundStyle(.white)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .shadow(color: .black.opacity(0.85), radius: 3, x: 0, y: 1)
            .frame(maxWidth: .infinity)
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
    let title: String
    let videos: [VideoRelatedRow]
    let currentVideoCode: String
    let onSelect: (String) -> Void
    let onDismiss: () -> Void

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .trailing) {
                Color.black.opacity(0.22)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onDismiss)
                VStack(spacing: 0) {
                    HStack {
                        Text(title.isEmpty ? "系列影片" : title)
                            .font(.headline)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        KSPlayerIconButton(systemImage: "xmark", label: "关闭选集", action: onDismiss)
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, max(proxy.safeAreaInsets.top, 12))
                    Divider().overlay(.white.opacity(0.25))
                    ScrollViewReader { scroll in
                        ScrollView {
                            LazyVStack(spacing: 8) {
                                ForEach(videos) { video in
                                    episodeRow(video)
                                        .id(video.videoCode)
                                }
                            }
                            .padding(12)
                        }
                        .onAppear { scroll.scrollTo(currentVideoCode, anchor: .center) }
                    }
                }
                .padding(.bottom, proxy.safeAreaInsets.bottom)
                .frame(width: min(370, proxy.size.width * 0.82), height: proxy.size.height)
                .background(.black.opacity(0.82))
                .accessibilityElement(children: .contain)
                .accessibilityAddTraits(.isModal)
            }
            .foregroundStyle(.white)
        }
    }

    private func episodeRow(_ video: VideoRelatedRow) -> some View {
        let selected = video.videoCode == currentVideoCode
        return Button {
            if selected { onDismiss() } else { onSelect(video.videoCode) }
        } label: {
            HStack(spacing: 10) {
                CachedRemoteImage(urlString: video.coverUrl)
                    .frame(width: 100, height: 60)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 5) {
                    Text(video.title).font(.subheadline.weight(selected ? .semibold : .regular)).lineLimit(2)
                    if selected {
                        Label("正在播放", systemImage: "play.fill").font(.caption)
                    } else if let duration = video.duration {
                        Text(duration).font(.caption).foregroundStyle(.white.opacity(0.7))
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected ? Color.white.opacity(0.14) : .clear, in: RoundedRectangle(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
