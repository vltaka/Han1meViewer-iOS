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

    @AppStorage(SeriesVideoPreferenceKey.layout) private var layout = SeriesVideoPreferenceKey.defaultLayout
    @AppStorage(SeriesVideoPreferenceKey.listCoverWidth) private var storedListCoverWidth = SeriesVideoPreferenceKey.defaultListCoverWidth
    @AppStorage(SeriesVideoPreferenceKey.gridColumnCount) private var storedGridColumnCount = SeriesVideoPreferenceKey.automaticGridColumnCount
    @State private var isShowingSettings = false
    @ScaledMetric(relativeTo: .body) private var listMinimumTextWidth: CGFloat = VideoCoverSizing.listMinimumTextWidth

    private func effectiveListCoverWidth(_ containerWidth: CGFloat) -> CGFloat {
        RelatedVideoPreferenceKey.effectiveLandscapeThumbnailWidth(
            storedWidth: storedListCoverWidth,
            containerWidth: containerWidth,
            minimumTextWidth: listMinimumTextWidth,
            coverLayout: .landscape
        )
    }

    private func gridContentWidth(_ containerWidth: CGFloat) -> CGFloat {
        guard containerWidth.isFinite, containerWidth > 0 else { return 0 }
        return max(1, containerWidth - 24)
    }

    private func effectiveGridColumnCount(_ containerWidth: CGFloat) -> Int {
        RelatedVideoPreferenceKey.effectivePortraitColumnCount(
            storedCount: storedGridColumnCount,
            defaultCount: 2,
            containerWidth: gridContentWidth(containerWidth)
        )
    }

    var body: some View {
        CompatibleNavigationStack {
            GeometryReader { container in
                ScrollView {
                if layout == "grid" {
                    LazyVGrid(
                        columns: RelatedVideoPreferenceKey.gridColumns(count: effectiveGridColumnCount(container.size.width)),
                        spacing: RelatedVideoPreferenceKey.gridSpacing
                    ) {
                        ForEach(videos) { video in
                            Button {
                                onSelectVideo(video.videoCode)
                            } label: {
                                RelatedVideoCard(
                                    video: video,
                                    showPlaying: showPlaying,
                                    coverLayout: .landscape,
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
                            Button {
                                onSelectVideo(video.videoCode)
                            } label: {
                                TabletRelatedVideoRow(
                                    video: video,
                                    showPlaying: showPlaying,
                                    thumbnailWidth: effectiveListCoverWidth(container.size.width),
                                    coverLayout: .landscape
                                )
                            }
                            .buttonStyle(.plain)

                            Divider()
                                .padding(.leading, effectiveListCoverWidth(container.size.width) + 28)
                        }
                    }
                }
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        isShowingSettings = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(Text("系列影片显示设置"))
                }
            }
            .sheet(isPresented: $isShowingSettings) {
                SeriesVideosSettingsSheet(
                    containerWidth: container.size.width
                )
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private enum SeriesVideoPreferenceKey {
    static let layout = "video_detail_series_layout"
    static let listCoverWidth = "video_detail_series_list_cover_width"
    static let gridColumnCount = "video_detail_series_grid_column_count"
    static let defaultLayout = "list"
    static let defaultListCoverWidth = RelatedVideoPreferenceKey.defaultLandscapeThumbnailWidth
    static let automaticGridColumnCount = RelatedVideoPreferenceKey.automaticGridColumnCount
}

private struct SeriesVideosSettingsSheet: View {
    let containerWidth: CGFloat

    @Environment(\.dismiss) private var dismiss
    @ScaledMetric(relativeTo: .body) private var listMinimumTextWidth: CGFloat = VideoCoverSizing.listMinimumTextWidth
    @AppStorage(SeriesVideoPreferenceKey.layout) private var layout = SeriesVideoPreferenceKey.defaultLayout
    @AppStorage(SeriesVideoPreferenceKey.listCoverWidth) private var storedListCoverWidth = SeriesVideoPreferenceKey.defaultListCoverWidth
    @AppStorage(SeriesVideoPreferenceKey.gridColumnCount) private var storedGridColumnCount = SeriesVideoPreferenceKey.automaticGridColumnCount

    private var listCoverWidthRange: ClosedRange<Double> {
        VideoCoverSizing.boundedListCoverWidthRange(
            maximumWidth: RelatedVideoPreferenceKey.maximumLandscapeThumbnailWidth(
                containerWidth: containerWidth,
                minimumTextWidth: listMinimumTextWidth,
                coverLayout: .landscape
            ),
            minimumWidth: RelatedVideoPreferenceKey.minimumThumbnailWidth
        )
    }

    private var effectiveListCoverWidth: CGFloat {
        RelatedVideoPreferenceKey.effectiveLandscapeThumbnailWidth(
            storedWidth: storedListCoverWidth,
            containerWidth: containerWidth,
            minimumTextWidth: listMinimumTextWidth,
            coverLayout: .landscape
        )
    }

    private var preferredGridColumnCount: Int {
        storedGridColumnCount == SeriesVideoPreferenceKey.automaticGridColumnCount
            ? 2
            : min(RelatedVideoPreferenceKey.maximumPortraitColumnCount, max(1, storedGridColumnCount))
    }

    private var gridContentWidth: CGFloat {
        guard containerWidth.isFinite, containerWidth > 0 else { return 0 }
        return max(1, containerWidth - 24)
    }

    private var effectiveGridColumnCount: Int {
        RelatedVideoPreferenceKey.effectivePortraitColumnCount(
            storedCount: storedGridColumnCount,
            defaultCount: 2,
            containerWidth: gridContentWidth
        )
    }

    private var gridColumnBinding: Binding<Int> {
        Binding(
            get: { preferredGridColumnCount },
            set: { storedGridColumnCount = min(RelatedVideoPreferenceKey.maximumPortraitColumnCount, max(1, $0)) }
        )
    }

    var body: some View {
        CompatibleNavigationStack {
            Form {
                Section {
                    Picker("显示方式", selection: $layout) {
                        Text("列表").tag("list")
                        Text("网格").tag("grid")
                    }
                    .pickerStyle(.segmented)
                }

                if layout == "list" {
                    Section {
                        ListCoverWidthControl(
                            title: "列表封面大小",
                            value: $storedListCoverWidth,
                            effectiveWidth: effectiveListCoverWidth,
                            range: listCoverWidthRange,
                            step: 1
                        )
                    } footer: {
                        Text("封面保持原比例；窗口空间不足时最大值会按当前可用空间收窄，不会影响其他页面。")
                    }
                } else {
                    Section {
                        Stepper(value: gridColumnBinding, in: 1...RelatedVideoPreferenceKey.maximumPortraitColumnCount) {
                            HStack {
                                Text("网格列数")
                                Spacer()
                                Text(
                                    effectiveGridColumnCount == preferredGridColumnCount
                                        ? "\(preferredGridColumnCount) 列"
                                        : "\(preferredGridColumnCount) 列（当前 \(effectiveGridColumnCount) 列）"
                                )
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                            }
                        }
                    } footer: {
                        Text("列数按当前窗口宽度适配，窄屏会自动减少列数。")
                    }
                }

                Section {
                    Button("恢复默认") {
                        layout = SeriesVideoPreferenceKey.defaultLayout
                        storedListCoverWidth = SeriesVideoPreferenceKey.defaultListCoverWidth
                        storedGridColumnCount = SeriesVideoPreferenceKey.automaticGridColumnCount
                    }
                } footer: {
                    Text("此设置只影响当前系列影片弹层。")
                }
            }
            .navigationTitle("系列影片设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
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
    @Environment(\.playerStatusBarInset) private var statusBarInset
    let videos: [VideoRelatedRow]
    let videoFeature: VideoFeature
    let commentFeature: CommentFeature
    let coverLayout: VideoCoverLayout

    @AppStorage(RelatedVideoPreferenceKey.landscapeThumbnailWidth) private var storedLandscapeThumbnailWidth = RelatedVideoPreferenceKey.defaultLandscapeThumbnailWidth
    @AppStorage(RelatedVideoPreferenceKey.portraitGridColumnCount) private var storedPortraitGridColumnCount = RelatedVideoPreferenceKey.automaticGridColumnCount
    @AppStorage(RelatedVideoPreferenceKey.sidebarLayout) private var sidebarLayout = RelatedVideoPreferenceKey.defaultSidebarLayout
    @State private var containerWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .body) private var listMinimumTextWidth: CGFloat = VideoCoverSizing.listMinimumTextWidth

    private var effectiveListThumbnailWidth: CGFloat {
        RelatedVideoPreferenceKey.effectiveLandscapeThumbnailWidth(
            storedWidth: storedLandscapeThumbnailWidth,
            containerWidth: containerWidth,
            minimumTextWidth: listMinimumTextWidth,
            coverLayout: coverLayout
        )
    }

    // A zero width means layout has not been measured yet. Keep that sentinel
    // so the first frame uses the requested columns instead of flashing one.
    private var gridContentWidth: CGFloat {
        guard containerWidth.isFinite, containerWidth > 0 else { return 0 }
        return max(1, containerWidth - 24)
    }

    private var effectiveGridColumnCount: Int {
        RelatedVideoPreferenceKey.effectivePortraitColumnCount(
            storedCount: storedPortraitGridColumnCount,
            defaultCount: 2,
            containerWidth: gridContentWidth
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
                        containerWidth: containerWidth,
                        defaultPortraitColumnCount: 2
                    )
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)

                if sidebarLayout == "grid" {
                    LazyVGrid(
                        columns: RelatedVideoPreferenceKey.gridColumns(count: effectiveGridColumnCount),
                        spacing: RelatedVideoPreferenceKey.gridSpacing
                    ) {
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
                                    thumbnailWidth: effectiveListThumbnailWidth,
                                    coverLayout: coverLayout
                                )
                            }
                            .buttonStyle(.plain)

                            Divider()
                                .padding(.leading, effectiveListThumbnailWidth + 28)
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
        .padding(.top, statusBarInset)
        .padding(.bottom, 24)
    }
}

struct TabletRelatedVideoRow: View {
    let video: VideoRelatedRow
    let showPlaying: Bool
    let thumbnailWidth: CGFloat
    let coverLayout: VideoCoverLayout

    init(
        video: VideoRelatedRow,
        showPlaying: Bool = false,
        thumbnailWidth: CGFloat = 128,
        coverLayout: VideoCoverLayout = .landscape
    ) {
        self.video = video
        self.showPlaying = showPlaying
        self.thumbnailWidth = thumbnailWidth
        self.coverLayout = coverLayout
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VideoCardCover(
                urlString: video.coverUrl,
                resizeWidth: VideoCoverSizing.imageResizeWidth(
                    coverWidth: thumbnailWidth,
                    ratio: coverLayout.aspectRatio,
                    originalRatio: VideoCoverLayout.landscape.aspectRatio
                ),
                layout: coverLayout,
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
    static let sidebarLayout = "video_detail_related_sidebar_layout"
    static let defaultLandscapeThumbnailWidth = 128.0
    static let defaultSidebarLayout = "list"
    static let automaticGridColumnCount = 0
    static let minimumThumbnailWidth: CGFloat = 72
    static let maximumThumbnailWidth: CGFloat = CGFloat(VideoCoverSizing.listCoverWidthRange.upperBound)
    static let minimumGridCardWidth: CGFloat = 72
    static let maximumPortraitColumnCount = 6
    static let gridSpacing: CGFloat = 12

    static func maximumLandscapeThumbnailWidth(
        containerWidth: CGFloat,
        minimumTextWidth: CGFloat = VideoCoverSizing.listMinimumTextWidth,
        coverLayout: VideoCoverLayout = .landscape
    ) -> CGFloat {
        let rowMaximum = VideoCoverSizing.maximumEffectiveListCoverWidth(
            containerWidth: containerWidth,
            horizontalInsets: 32,
            minimumTextWidth: minimumTextWidth,
            spacing: VideoCoverSizing.listRowSpacing * 2
        )
        return VideoCoverSizing.heightLimitedListCoverWidth(rowMaximum, aspectRatio: coverLayout.aspectRatio)
    }

    static func thumbnailWidthRange(
        containerWidth: CGFloat,
        minimumTextWidth: CGFloat = VideoCoverSizing.listMinimumTextWidth,
        coverLayout: VideoCoverLayout = .landscape
    ) -> ClosedRange<Double> {
        VideoCoverSizing.boundedListCoverWidthRange(
            maximumWidth: maximumLandscapeThumbnailWidth(
                containerWidth: containerWidth,
                minimumTextWidth: minimumTextWidth,
                coverLayout: coverLayout
            ),
            minimumWidth: minimumThumbnailWidth
        )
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
        minimumTextWidth: CGFloat = VideoCoverSizing.listMinimumTextWidth,
        coverLayout: VideoCoverLayout = .landscape
    ) -> CGFloat {
        let rowWidth = VideoCoverSizing.effectiveListCoverWidth(
            storedWidth: preferredLandscapeThumbnailWidth(storedWidth),
            containerWidth: containerWidth,
            horizontalInsets: 32,
            minimumTextWidth: minimumTextWidth,
            spacing: VideoCoverSizing.listRowSpacing * 2,
            minimumWidth: minimumThumbnailWidth
        )
        return VideoCoverSizing.heightLimitedListCoverWidth(rowWidth, aspectRatio: coverLayout.aspectRatio)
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
    @AppStorage(RelatedVideoPreferenceKey.sidebarLayout)
    private var sidebarLayout = RelatedVideoPreferenceKey.defaultSidebarLayout

    private var thumbnailWidthRange: ClosedRange<Double> {
        RelatedVideoPreferenceKey.thumbnailWidthRange(
            containerWidth: containerWidth,
            minimumTextWidth: listMinimumTextWidth,
            coverLayout: coverLayout
        )
    }

    private var effectiveThumbnailWidth: CGFloat {
        RelatedVideoPreferenceKey.effectiveLandscapeThumbnailWidth(
            storedWidth: storedLandscapeThumbnailWidth,
            containerWidth: containerWidth,
            minimumTextWidth: listMinimumTextWidth,
            coverLayout: coverLayout
        )
    }

    private var preferredThumbnailWidth: Double {
        RelatedVideoPreferenceKey.preferredLandscapeThumbnailWidth(storedLandscapeThumbnailWidth)
    }

    private var selectedGridColumnCount: Int {
        storedPortraitGridColumnCount == RelatedVideoPreferenceKey.automaticGridColumnCount
            ? defaultPortraitColumnCount
            : min(RelatedVideoPreferenceKey.maximumPortraitColumnCount, max(1, storedPortraitGridColumnCount))
    }

    private var gridContentWidth: CGFloat {
        guard containerWidth.isFinite, containerWidth > 0 else { return 0 }
        return max(1, containerWidth - 24)
    }

    private var effectiveGridColumnCount: Int {
        RelatedVideoPreferenceKey.effectivePortraitColumnCount(
            storedCount: storedPortraitGridColumnCount,
            defaultCount: defaultPortraitColumnCount,
            containerWidth: gridContentWidth
        )
    }

    private var gridColumnCountBinding: Binding<Int> {
        Binding(
            get: { selectedGridColumnCount },
            set: {
                storedPortraitGridColumnCount = min(
                    RelatedVideoPreferenceKey.maximumPortraitColumnCount,
                    max(1, $0)
                )
            }
        )
    }

    var body: some View {
        Form {
            Section {
                Picker("显示方式", selection: $sidebarLayout) {
                    Text("列表").tag("list")
                    Text("网格").tag("grid")
                }
                .pickerStyle(.segmented)
            }

            if sidebarLayout == "list" {
                Section {
                    ListCoverWidthControl(
                        title: "缩略图宽度",
                        value: thumbnailWidthBinding,
                        effectiveWidth: effectiveThumbnailWidth,
                        range: thumbnailWidthRange,
                        step: 1
                    )
                } footer: {
                    Text("封面保持原比例；窗口空间不足或行高过大时临时缩小显示，不会改写偏好。")
                }
            } else {
                Section {
                    Stepper(value: gridColumnCountBinding, in: 1...RelatedVideoPreferenceKey.maximumPortraitColumnCount) {
                        HStack {
                            Text("网格列数")
                            Spacer()
                            Text(
                                effectiveGridColumnCount == selectedGridColumnCount
                                    ? "\(selectedGridColumnCount) 列"
                                    : "\(selectedGridColumnCount) 列（当前 \(effectiveGridColumnCount) 列）"
                            )
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                        }
                    }
                } footer: {
                    Text("列数按当前窗口宽度适配，窄屏会自动减少列数。")
                }
            }

            Section {
                Button("恢复默认") {
                    sidebarLayout = RelatedVideoPreferenceKey.defaultSidebarLayout
                    storedLandscapeThumbnailWidth = RelatedVideoPreferenceKey.defaultLandscapeThumbnailWidth
                    storedPortraitGridColumnCount = RelatedVideoPreferenceKey.automaticGridColumnCount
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
