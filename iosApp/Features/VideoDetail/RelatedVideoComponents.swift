import SwiftUI
import Han1meShared

struct HorizontalVideoSection: View {
    let title: String
    let subtitle: String?
    let videos: [VideoRelatedRow]
    let showPlaying: Bool
    let onOpenVideo: (String) -> Void

    @State private var isShowingAllVideos = false
    @State private var pendingVideoCode: String?
    @State private var isSelectionPending = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.headline)
                    if let subtitle, !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button {
                    isShowingAllVideos = true
                } label: {
                    Text("更多")
                        .font(.caption.weight(.semibold))
                }
                .accessibilityLabel(Text("查看全部\(title)"))
                .accessibilityValue(Text("共 \(videos.count) 部影片"))
            }

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 12) {
                    ForEach(videos) { video in
                        Button {
                            openVideoIfNeeded(video)
                        } label: {
                            RelatedVideoCard(video: video, showPlaying: showPlaying)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .sheet(isPresented: $isShowingAllVideos, onDismiss: openPendingVideo) {
            SeriesVideosSheet(
                title: title,
                videos: videos,
                showPlaying: showPlaying,
                onSelectVideo: selectVideo
            )
            .presentationDragIndicator(.visible)
        }
    }

    private func openVideoIfNeeded(_ video: VideoRelatedRow) {
        guard !showPlaying || !video.isPlaying else { return }
        onOpenVideo(video.videoCode)
    }

    private func selectVideo(_ videoCode: String) {
        guard !isSelectionPending else { return }
        isSelectionPending = true

        if showPlaying,
           videos.first(where: { $0.videoCode == videoCode })?.isPlaying == true {
            isShowingAllVideos = false
            return
        }

        pendingVideoCode = videoCode
        isShowingAllVideos = false
    }

    private func openPendingVideo() {
        isSelectionPending = false
        guard let videoCode = pendingVideoCode else { return }
        pendingVideoCode = nil
        onOpenVideo(videoCode)
    }
}

private struct SeriesVideosSheet: View {
    let title: String
    let videos: [VideoRelatedRow]
    let showPlaying: Bool
    let onSelectVideo: (String) -> Void

    var body: some View {
        CompatibleNavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(videos) { video in
                        Button {
                            onSelectVideo(video.videoCode)
                        } label: {
                            TabletRelatedVideoRow(
                                video: video,
                                showPlaying: showPlaying
                            )
                            .accessibilityElement(children: .combine)
                        }
                        .buttonStyle(.plain)

                        Divider()
                            .padding(.leading, 156)
                    }
                }
                .padding(.bottom, 24)
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

struct RelatedVideoGrid: View {
    let videos: [VideoRelatedRow]
    let videoFeature: VideoFeature
    let commentFeature: CommentFeature
    let coverLayout: VideoCoverLayout

    private var columns: [GridItem] {
        let count = coverLayout == .hanimePortrait ? 3 : 2
        return Array(repeating: GridItem(.flexible(minimum: 0), spacing: 12), count: count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("相关影片")
                .font(.headline)

            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(videos) { video in
                    NavigationLink {
                        VideoDetailView(videoCode: video.videoCode, videoFeature: videoFeature, commentFeature: commentFeature)
                    } label: {
                        RelatedVideoCard(
                            video: video,
                            showPlaying: false,
                            coverLayout: coverLayout,
                            expandsToFillWidth: true
                        )
                    }
                    .buttonStyle(.plain)
                    .frame(maxWidth: .infinity)
                }
            }
        }
    }
}

struct TabletRelatedSidebar: View {
    let videos: [VideoRelatedRow]
    let videoFeature: VideoFeature
    let commentFeature: CommentFeature
    let coverLayout: VideoCoverLayout

    @AppStorage(RelatedVideoPreferenceKey.landscapeThumbnailWidth) private var storedLandscapeThumbnailWidth = RelatedVideoPreferenceKey.defaultLandscapeThumbnailWidth
    @AppStorage(RelatedVideoPreferenceKey.portraitGridColumnCount) private var storedPortraitGridColumnCount = RelatedVideoPreferenceKey.automaticGridColumnCount
    @State private var containerWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .body) private var listMinimumTextWidth: CGFloat = VideoCoverSizing.listMinimumTextWidth

    private var effectiveLandscapeThumbnailWidth: CGFloat {
        RelatedVideoPreferenceKey.effectiveLandscapeThumbnailWidth(
            storedWidth: storedLandscapeThumbnailWidth,
            containerWidth: containerWidth,
            minimumTextWidth: listMinimumTextWidth
        )
    }

    // A zero width means layout has not been measured yet. Keep that sentinel
    // so the first frame uses the requested columns instead of flashing one.
    private var portraitGridWidth: CGFloat {
        guard containerWidth.isFinite, containerWidth > 0 else { return 0 }
        return max(1, containerWidth - 24)
    }

    private var effectivePortraitColumnCount: Int {
        RelatedVideoPreferenceKey.effectivePortraitColumnCount(
            storedCount: storedPortraitGridColumnCount,
            defaultCount: 2,
            containerWidth: portraitGridWidth
        )
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("相关影片")
                        .font(.headline)
                    Spacer()
                    RelatedVideoSettingsButton(
                        coverLayout: coverLayout,
                        containerWidth: coverLayout == .hanimePortrait ? portraitGridWidth : containerWidth,
                        defaultPortraitColumnCount: 2
                    )
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                if coverLayout == .hanimePortrait {
                    LazyVGrid(
                        columns: RelatedVideoPreferenceKey.gridColumns(count: effectivePortraitColumnCount),
                        spacing: 12
                    ) {
                        ForEach(videos) { video in
                            NavigationLink {
                                VideoDetailView(videoCode: video.videoCode, videoFeature: videoFeature, commentFeature: commentFeature)
                            } label: {
                                RelatedVideoCard(
                                    video: video,
                                    showPlaying: false,
                                    coverLayout: .hanimePortrait,
                                    expandsToFillWidth: true
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 12)
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(videos) { video in
                            NavigationLink {
                                VideoDetailView(videoCode: video.videoCode, videoFeature: videoFeature, commentFeature: commentFeature)
                            } label: {
                                TabletRelatedVideoRow(
                                    video: video,
                                    thumbnailWidth: effectiveLandscapeThumbnailWidth
                                )
                            }
                            .buttonStyle(.plain)

                            Divider()
                                .padding(.leading, effectiveLandscapeThumbnailWidth + 28)
                        }
                    }
                }
            }
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: RelatedVideoContainerWidthPreferenceKey.self, value: proxy.size.width)
                }
            }
            .onPreferenceChange(RelatedVideoContainerWidthPreferenceKey.self) { width in
                guard width.isFinite, width > 0 else { return }
                containerWidth = width
            }
        }
        .padding(.bottom, 24)
    }
}

struct TabletRelatedVideoRow: View {
    let video: VideoRelatedRow
    let showPlaying: Bool
    let thumbnailWidth: CGFloat

    init(video: VideoRelatedRow, showPlaying: Bool = false, thumbnailWidth: CGFloat = 128) {
        self.video = video
        self.showPlaying = showPlaying
        self.thumbnailWidth = thumbnailWidth
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VideoCardCover(
                urlString: video.coverUrl,
                resizeWidth: VideoCoverSizing.imageResizeWidth(
                    coverWidth: thumbnailWidth,
                    ratio: VideoCoverLayout.landscape.aspectRatio,
                    originalRatio: VideoCoverLayout.landscape.aspectRatio
                ),
                layout: .landscape,
                cornerRadius: 8
            ) {
                VStack {
                    Spacer()
                    HStack(spacing: 6) {
                        if showPlaying && video.isPlaying {
                            Text("正在播放")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.regularMaterial, in: Capsule())
                        }

                        Spacer()

                        if let duration = video.duration, !duration.isEmpty {
                            Text(duration)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(.black.opacity(0.65), in: Capsule())
                        }
                    }
                    .padding(5)
                }
            }
            .frame(width: thumbnailWidth)

            VStack(alignment: .leading, spacing: 6) {
                Text(video.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                if !video.metadata.isEmpty {
                    Text(video.metadata)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }
}

private enum RelatedVideoPreferenceKey {
    static let landscapeThumbnailWidth = "video_detail_related_landscape_thumbnail_width"
    static let portraitGridColumnCount = "video_detail_related_portrait_grid_column_count"
    static let defaultLandscapeThumbnailWidth = 128.0
    static let automaticGridColumnCount = 0
    static let minimumThumbnailWidth: CGFloat = 72
    static let maximumThumbnailWidth: CGFloat = CGFloat(VideoCoverSizing.listCoverWidthRange.upperBound)
    static let minimumGridCardWidth: CGFloat = 72
    static let maximumPortraitColumnCount = 6
    static let gridSpacing: CGFloat = 12

    static func thumbnailWidthRange(containerWidth: CGFloat) -> ClosedRange<Double> {
        Double(minimumThumbnailWidth)...Double(maximumThumbnailWidth)
    }

    static func preferredLandscapeThumbnailWidth(_ storedWidth: Double) -> Double {
        VideoCoverSizing.normalizedPreferredListCoverWidth(
            storedWidth.isFinite && storedWidth > 0 ? storedWidth : defaultLandscapeThumbnailWidth,
            minimumWidth: minimumThumbnailWidth
        )
    }

    static func effectiveLandscapeThumbnailWidth(
        storedWidth: Double,
        containerWidth: CGFloat,
        minimumTextWidth: CGFloat = VideoCoverSizing.listMinimumTextWidth
    ) -> CGFloat {
        VideoCoverSizing.effectiveListCoverWidth(
            storedWidth: preferredLandscapeThumbnailWidth(storedWidth),
            containerWidth: containerWidth,
            horizontalInsets: 32,
            minimumTextWidth: minimumTextWidth,
            spacing: VideoCoverSizing.listRowSpacing * 2,
            minimumWidth: minimumThumbnailWidth
        )
    }

    static func effectivePortraitColumnCount(
        storedCount: Int,
        defaultCount: Int,
        containerWidth: CGFloat
    ) -> Int {
        let requested = storedCount == automaticGridColumnCount
            ? defaultCount
            : min(maximumPortraitColumnCount, max(1, storedCount))
        guard containerWidth.isFinite, containerWidth > 0 else { return requested }

        let fittingCount = max(
            1,
            Int(floor((containerWidth + gridSpacing) / (minimumGridCardWidth + gridSpacing)))
        )
        return min(requested, fittingCount)
    }

    static func gridColumns(count: Int) -> [GridItem] {
        let boundedCount = min(maximumPortraitColumnCount, max(1, count))
        return Array(
            repeating: GridItem(.flexible(minimum: 0), spacing: gridSpacing, alignment: .top),
            count: boundedCount
        )
    }
}

private struct RelatedVideoContainerWidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        if next.isFinite, next > 0 {
            value = max(value, next)
        }
    }
}

private struct RelatedVideoSettingsButton: View {
    let coverLayout: VideoCoverLayout
    let containerWidth: CGFloat
    let defaultPortraitColumnCount: Int

    @State private var isShowingSettings = false

    var body: some View {
        Button {
            isShowingSettings = true
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.body.weight(.semibold))
                .frame(minWidth: 36, minHeight: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text("相关影片设置"))
        .sheet(isPresented: $isShowingSettings) {
            CompatibleNavigationStack {
                RelatedVideoSettingsSheet(
                    coverLayout: coverLayout,
                    containerWidth: containerWidth,
                    defaultPortraitColumnCount: defaultPortraitColumnCount
                )
            }
            .presentationDetents([.medium])
            .presentationDragIndicator(.visible)
        }
    }
}

private struct RelatedVideoSettingsSheet: View {
    let coverLayout: VideoCoverLayout
    let containerWidth: CGFloat
    let defaultPortraitColumnCount: Int

    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .body) private var listMinimumTextWidth: CGFloat = VideoCoverSizing.listMinimumTextWidth
    @AppStorage(RelatedVideoPreferenceKey.landscapeThumbnailWidth)
    private var storedLandscapeThumbnailWidth = RelatedVideoPreferenceKey.defaultLandscapeThumbnailWidth
    @AppStorage(RelatedVideoPreferenceKey.portraitGridColumnCount)
    private var storedPortraitGridColumnCount = RelatedVideoPreferenceKey.automaticGridColumnCount

    private var thumbnailWidthRange: ClosedRange<Double> {
        RelatedVideoPreferenceKey.thumbnailWidthRange(containerWidth: containerWidth)
    }

    private var effectiveThumbnailWidth: CGFloat {
        RelatedVideoPreferenceKey.effectiveLandscapeThumbnailWidth(
            storedWidth: storedLandscapeThumbnailWidth,
            containerWidth: containerWidth,
            minimumTextWidth: listMinimumTextWidth
        )
    }

    private var preferredThumbnailWidth: Double {
        RelatedVideoPreferenceKey.preferredLandscapeThumbnailWidth(storedLandscapeThumbnailWidth)
    }

    private var selectedPortraitColumnCount: Int {
        storedPortraitGridColumnCount == RelatedVideoPreferenceKey.automaticGridColumnCount
            ? defaultPortraitColumnCount
            : min(RelatedVideoPreferenceKey.maximumPortraitColumnCount, max(1, storedPortraitGridColumnCount))
    }

    private var effectivePortraitColumnCount: Int {
        RelatedVideoPreferenceKey.effectivePortraitColumnCount(
            storedCount: storedPortraitGridColumnCount,
            defaultCount: defaultPortraitColumnCount,
            containerWidth: containerWidth
        )
    }

    private var portraitColumnCountBinding: Binding<Double> {
        Binding(
            get: { Double(selectedPortraitColumnCount) },
            set: {
                storedPortraitGridColumnCount = min(
                    RelatedVideoPreferenceKey.maximumPortraitColumnCount,
                    max(1, Int($0.rounded()))
                )
            }
        )
    }

    var body: some View {
        Form {
            if coverLayout == .landscape {
                Section {
                    HStack {
                        Text("缩略图宽度")
                        Spacer()
                        Text("设定 \(Int(preferredThumbnailWidth.rounded())) pt · 当前 \(Int(effectiveThumbnailWidth.rounded())) pt")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    if thumbnailWidthRange.lowerBound < thumbnailWidthRange.upperBound {
                        Slider(value: thumbnailWidthBinding, in: thumbnailWidthRange, step: 1) {
                            Text("缩略图宽度")
                        } minimumValueLabel: {
                            Text("\(Int(thumbnailWidthRange.lowerBound.rounded()))")
                                .font(.caption)
                        } maximumValueLabel: {
                            Text("\(Int(thumbnailWidthRange.upperBound.rounded()))")
                                .font(.caption)
                        }
                        .accessibilityValue(Text("设定 \(Int(preferredThumbnailWidth.rounded())) pt · 当前 \(Int(effectiveThumbnailWidth.rounded())) pt"))
                    }
                } footer: {
                    Text("横版影片继续以列表显示；行高会随封面和文字内容自然变化。窗口空间不足时只临时限幅，不会覆盖已保存偏好。")
                }
            } else {
                Section {
                    HStack {
                        Text("网格列数")
                        Spacer()
                        Text(
                            effectivePortraitColumnCount == selectedPortraitColumnCount
                                ? "\(selectedPortraitColumnCount) 列"
                                : "\(selectedPortraitColumnCount) 列（当前 \(effectivePortraitColumnCount) 列）"
                        )
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }

                    Slider(
                        value: portraitColumnCountBinding,
                        in: 1...Double(RelatedVideoPreferenceKey.maximumPortraitColumnCount),
                        step: 1
                    ) {
                        Text("网格列数")
                    } minimumValueLabel: {
                        Text("1")
                    } maximumValueLabel: {
                        Text("\(RelatedVideoPreferenceKey.maximumPortraitColumnCount)")
                    }
                    .accessibilityValue(
                        Text("设置 \(selectedPortraitColumnCount) 列，当前 \(effectivePortraitColumnCount) 列")
                    )
                } footer: {
                    Text("竖版影片继续以网格显示；窄屏会按可用宽度限制列数。")
                }
            }

            Section {
                Button("恢复默认") {
                    if coverLayout == .landscape {
                        storedLandscapeThumbnailWidth = RelatedVideoPreferenceKey.defaultLandscapeThumbnailWidth
                    } else {
                        storedPortraitGridColumnCount = RelatedVideoPreferenceKey.automaticGridColumnCount
                    }
                }
            } footer: {
                Text("此设置只影响播放页的相关影片。")
            }
        }
        .navigationTitle("相关影片设置")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") { dismiss() }
            }
        }
    }

    private var thumbnailWidthBinding: Binding<Double> {
        Binding(
            get: { preferredThumbnailWidth },
            set: {
                storedLandscapeThumbnailWidth = VideoCoverSizing.normalizedPreferredListCoverWidth(
                    $0,
                    minimumWidth: RelatedVideoPreferenceKey.minimumThumbnailWidth
                )
            }
        )
    }
}

struct RelatedVideoCard: View {
    let video: VideoRelatedRow
    let showPlaying: Bool
    var coverLayout: VideoCoverLayout = .landscape
    var expandsToFillWidth = false

    @ViewBuilder
    var body: some View {
        if expandsToFillWidth {
            cardContent
                .videoCardSurface()
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            cardContent
                .frame(width: 172, alignment: .leading)
                .videoCardSurface()
        }
    }

    private var cardContent: some View {
        VStack(alignment: .leading, spacing: 6) {
            VideoCardCover(
                urlString: video.coverUrl,
                resizeWidth: expandsToFillWidth ? 360 : 172,
                layout: coverLayout
            ) {
                if showPlaying && video.isPlaying {
                    VStack {
                        Spacer()
                        HStack {
                            Text("正在播放")
                                .font(.caption2.weight(.bold))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(.regularMaterial, in: Capsule())
                            Spacer()
                        }
                        .padding(6)
                    }
                }
            }

            Text(video.title)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .frame(height: 38, alignment: .topLeading)

            if coverLayout == .landscape {
                if !video.metadata.isEmpty {
                    Text(video.metadata)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .frame(height: 34, alignment: .topLeading)
                } else {
                    Color.clear.frame(height: 34)
                }
            }
        }
    }
}

extension VideoDetailScreenSnapshot {
    var coverURL: URL? {
        coverUrl.flatMap(URL.init(string:))
    }
}

extension VideoRelatedRow {
    var coverURL: URL? {
        coverUrl.flatMap(URL.init(string:))
    }
}
