import Foundation
import SwiftUI
import UIKit
import Han1meShared

/// Download manager screen pushed from MineView. Both layouts retain playback,
/// pause/resume/retry, progress and deletion for every download state.
struct DownloadsView: View {
    let environment: SharedAppEnvironment
    @ObservedObject private var manager = DownloadManager.shared
    @AppStorage("mine.downloads.layout") private var layout = "list"
    @AppStorage("mine.downloads.columns") private var gridColumnCount = 3
    @AppStorage("mine.downloads.list-cover-width") private var listCoverWidth = 96.0
    @State private var listRowContentWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .body) private var listMinimumTextWidth: CGFloat = VideoCoverSizing.listMinimumTextWidth
    @State private var showingDisplaySettings = false

    init(environment: SharedAppEnvironment) {
        self.environment = environment
    }

    var body: some View {
        GeometryReader { container in
            Group {
                if manager.items.isEmpty {
                    emptyState
                } else if layout == "grid" {
                    grid(containerWidth: container.size.width)
                } else {
                    list(containerWidth: container.size.width)
                }
            }
            .onPreferenceChange(ListCoverRowWidthPreferenceKey.self) { listRowContentWidth = $0 }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showingDisplaySettings = true } label: {
                        Image(systemName: "slider.horizontal.3").frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("显示设置")
                }
            }
            .sheet(isPresented: $showingDisplaySettings) {
                displaySettings(containerWidth: container.size.width)
            }
        }
        .navigationTitle("下载")
        .navigationBarTitleDisplayMode(.inline)
        .hidesTabBarOnAppear()
        .logScreen("Downloads")
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "arrow.down.circle")
                .font(.largeTitle).foregroundStyle(.secondary)
            Text("暂无下载").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func list(containerWidth: CGFloat) -> some View {
        let coverWidth = effectiveListWidth(containerWidth, hasDownloadButton: true)
        let finishedCoverWidth = effectiveListWidth(containerWidth, hasDownloadButton: false)
        return List {
            ForEach(manager.items) { item in
                row(item, coverWidth: item.isFinished ? finishedCoverWidth : coverWidth, isGrid: false)
            }
        }
        .listStyle(.insetGrouped)
    }

    private func grid(containerWidth: CGFloat) -> some View {
        let count = effectiveColumns(containerWidth)
        let width = max(1, (containerWidth - 32 - CGFloat(count - 1) * 12) / CGFloat(count) - 16)
        return ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 12), count: count), spacing: 12) {
                ForEach(manager.items) { item in
                    row(item, coverWidth: width, isGrid: true)
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    @ViewBuilder
    private func row(_ item: DownloadUIItem, coverWidth: CGFloat, isGrid: Bool) -> some View {
        let content = DownloadRow(item: item, coverWidth: coverWidth, isGrid: isGrid) {
            switch item.state {
            case .downloading, .queued:
                manager.pause(item)
            case .paused, .failed:
                manager.resume(item)
            case .finished:
                break
            }
        }

        Group {
            if item.isFinished {
                NavigationLink {
                    LocalVideoPlayerView(
                        videoCode: item.videoCode,
                        quality: item.quality,
                        title: item.title,
                        fileURL: item.localFileURL
                    )
                } label: { content }
            } else {
                content
            }
        }
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { manager.delete(item) } label: {
                Label("删除", systemImage: "trash")
            }
        }
        .contextMenu {
            Button(role: .destructive) { manager.delete(item) } label: {
                Label("删除", systemImage: "trash")
            }
        }
    }

    private func maximumColumns(_ width: CGFloat) -> Int {
        max(1, min(9, Int(max(1, width - 20) / 152)))
    }

    private func effectiveColumns(_ width: CGFloat) -> Int {
        min(maximumColumns(width), max(1, gridColumnCount))
    }

    private func maximumListWidth(_ width: CGFloat, hasDownloadButton: Bool? = nil) -> CGFloat {
        let reservesButton = hasDownloadButton ?? manager.items.contains { !$0.isFinished }
        return VideoCoverSizing.maximumEffectiveListCoverWidth(
            containerWidth: width,
            measuredRowWidth: listRowContentWidth,
            horizontalInsets: 84,
            trailingAccessoryWidth: reservesButton ? 44 + VideoCoverSizing.listRowSpacing : 0,
            minimumTextWidth: listMinimumTextWidth
        )
    }

    private func effectiveListWidth(_ width: CGFloat, hasDownloadButton: Bool? = nil) -> CGFloat {
        let reservesButton = hasDownloadButton ?? manager.items.contains { !$0.isFinished }
        return VideoCoverSizing.effectiveListCoverWidth(
            storedWidth: listCoverWidth,
            containerWidth: width,
            measuredRowWidth: listRowContentWidth,
            horizontalInsets: 84,
            trailingAccessoryWidth: reservesButton ? 44 + VideoCoverSizing.listRowSpacing : 0,
            minimumTextWidth: listMinimumTextWidth
        )
    }

    private func displaySettings(containerWidth: CGFloat) -> some View {
        CompatibleNavigationStack {
            Form {
                Section {
                    Picker("显示方式", selection: $layout) {
                        Text("列表").tag("list")
                        Text("网格").tag("grid")
                    }
                    .pickerStyle(.segmented)
                    if layout == "grid" {
                        Stepper("列数：\(effectiveColumns(containerWidth))", value: Binding(
                            get: { effectiveColumns(containerWidth) },
                            set: { gridColumnCount = $0 }
                        ), in: 1...maximumColumns(containerWidth))
                    } else {
                        ListCoverWidthControl(
                            title: "列表封面大小",
                            value: $listCoverWidth,
                            effectiveWidth: effectiveListWidth(containerWidth),
                            maximumWidth: maximumListWidth(containerWidth),
                            step: 4
                        )
                    }
                } footer: {
                    Text("设置自动保存，仅影响下载页面。网格中长按卡片可删除下载。")
                }
            }
            .navigationTitle("显示设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { showingDisplaySettings = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct DownloadRow: View {
    let item: DownloadUIItem
    let coverWidth: CGFloat
    let isGrid: Bool
    let onToggle: () -> Void

    var body: some View {
        Group {
            if isGrid {
                VStack(alignment: .leading, spacing: 8) {
                    cover
                    details
                    if !item.isFinished {
                        HStack {
                            Spacer(minLength: 0)
                            toggleButton
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .videoCardSurface()
            } else {
                HStack(spacing: 12) {
                    cover
                    details
                    if !item.isFinished { toggleButton }
                }
                .measureListCoverRowWidth()
                .padding(.vertical, 4)
            }
        }
        .foregroundStyle(.primary)
    }

    private var cover: some View {
        DownloadCoverImage(item: item, resizeWidth: coverWidth)
            .frame(width: coverWidth, height: coverWidth * 9 / 16)
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: isGrid ? 10 : 6))
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.title)
                .lineLimit(2)
                .font(.subheadline)
                .frame(maxWidth: .infinity, minHeight: isGrid ? 38 : nil, alignment: .topLeading)
            Text(statusLine)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !item.isFinished {
                ProgressView(value: item.progress)
                    .tint(item.state == .failed ? .red : .accentColor)
            }
        }
    }

    private var toggleButton: some View {
        Button(action: onToggle) {
            Image(systemName: toggleIcon)
                .font(.title3)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(toggleLabel)
    }

    private var toggleLabel: String {
        switch item.state {
        case .downloading, .queued: return String(localized: "暂停")
        case .paused: return String(localized: "继续")
        case .failed: return String(localized: "重试")
        case .finished: return String(localized: "已完成")
        }
    }

    private var toggleIcon: String {
        switch item.state {
        case .downloading, .queued: return "pause.circle"
        case .paused, .failed: return "arrow.clockwise.circle"
        case .finished: return "checkmark.circle.fill"
        }
    }

    private var statusLine: String {
        let pct = Int(item.progress * 100)
        let statusAndQuality: String
        switch item.state {
        case .queued: statusAndQuality = String(localized: "排队中 · \(item.quality)")
        case .downloading: statusAndQuality = String(localized: "下载中 \(pct)% · \(item.quality)")
        case .paused: statusAndQuality = String(localized: "已暂停 \(pct)% · \(item.quality)")
        case .finished: statusAndQuality = String(localized: "已完成 · \(item.quality)")
        case .failed: statusAndQuality = String(localized: "下载失败，点击重试 · \(item.quality)")
        }
        return "\(statusAndQuality) · \(fileSizeText)"
    }

    private var fileSizeText: String {
        let bytes: Int64
        if item.isFinished,
           let actualSize = try? item.localFileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize,
           actualSize > 0 {
            bytes = Int64(actualSize)
        } else if item.totalBytes > 0 {
            bytes = item.totalBytes
        } else {
            return String(localized: "大小未知")
        }
        return ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

private struct DownloadCoverImage: View {
    let item: DownloadUIItem
    let resizeWidth: CGFloat

    var body: some View {
        if let image = UIImage(contentsOfFile: item.localCoverURL.path) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            CachedRemoteImage(urlString: item.coverUrl, resizeWidth: resizeWidth)
        }
    }
}
