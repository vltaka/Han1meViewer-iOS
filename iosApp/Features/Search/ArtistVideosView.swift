import SwiftUI
import UIKit
import Han1meShared

/// Generic grid-layout list of search results, used as the destination for
/// every "show more videos like X" entry point: artist tap, tag tap, home-
/// page banner / category 更多. Reuses `SearchViewModel` / `SearchFeature`
/// so the result list shares the same pagination / loading-more semantics
/// as the main search page, without ever switching the user to the search
/// tab itself.
///
/// Two modes:
/// - `.artist(name)` — runs `/search?query=<name>` and keeps exact artist
///   matches; used by artist cards to exclude title/tag keyword collisions.
/// - `.subscribedArtist(name)` — runs `/subscriptions?query=<name>`; used by
///   following cards because that endpoint returns the complete author list.
/// - `.keyword(name)` — runs `/search?query=<name>`; used by tag entry points.
/// - `.homeSection(request)` — runs the canonical home-section filter
///   (`SearchFilterState.homeSection(...)`); used by the home banner /
///   category 更多 buttons.
struct ArtistVideosView: View {
    /// Title shown in the navigation bar.
    let title: String
    let mode: Mode
    private let videoFeature: VideoFeature
    private let commentFeature: CommentFeature
    @StateObject private var viewModel: SearchViewModel
    @State private var didStartLoading = false
    @State private var showingCoverSettings = false
    @AppStorage(VideoCoverSizing.gridColumnCountKey) private var storedColumnCount = VideoCoverSizing.defaultGridColumnCount
    @AppStorage(VideoCoverSizing.gridAspectRatioKey) private var storedCoverRatio = VideoCoverSizing.automatic
    @AppStorage(VideoCoverSizing.artistAspectRatioKey) private var storedArtistCoverRatio = VideoCoverSizing.automatic
    @AppStorage(VideoCoverSizing.artistGridColumnCountKey) private var storedArtistGridColumnCount = VideoCoverSizing.defaultArtistGridColumnCount
    @AppStorage(VideoCoverSizing.tagResultsAspectRatioKey) private var storedTagCoverRatio = VideoCoverSizing.automatic
    @AppStorage(VideoCoverSizing.tagResultsGridColumnCountKey) private var storedTagColumnCount = VideoCoverSizing.defaultGridColumnCount

    enum Mode {
        case artist(String)
        case subscribedArtist(String)
        case keyword(String)
        case homeSection(SearchLaunchRequest)
    }

    /// Convenience initialiser used by the artist card path. Same as the
    /// generic init below, with `mode = .artist(artistName)`. Kept so the
    /// existing `ArtistVideosView(artistName:...)` call sites at video-
    /// detail and following-list don't have to change.
    init(artistName: String, searchFeature: SearchFeature, videoFeature: VideoFeature, commentFeature: CommentFeature) {
        self.init(
            title: artistName,
            mode: .artist(artistName),
            searchFeature: searchFeature,
            videoFeature: videoFeature,
            commentFeature: commentFeature
        )
    }

    init(title: String, mode: Mode, searchFeature: SearchFeature, videoFeature: VideoFeature, commentFeature: CommentFeature) {
        self.title = title
        self.mode = mode
        self.videoFeature = videoFeature
        self.commentFeature = commentFeature
        _viewModel = StateObject(wrappedValue: SearchViewModel(searchFeature: searchFeature))
    }

    var body: some View {
        GeometryReader { container in
            content(
                containerWidth: container.size.width,
                isMarqueePaused: showingCoverSettings
            )
                .sheet(isPresented: $showingCoverSettings) {
                    CompatibleNavigationStack {
                        VideoCoverSettingsView(
                            scope: coverSettingsScope,
                            containerWidth: container.size.width,
                            originalCoverWidth: originalCoverWidth(containerWidth: container.size.width),
                            originalAspectRatio: coverLayout.aspectRatio
                        )
                    }
                    .presentationDetents([.medium, .large])
                }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if isHomeSection {
                HomeSectionFilterBar(
                    catalog: SearchOptionCatalog.shared,
                    filters: viewModel.filters,
                    onApply: applyHomeSectionFilters
                )
            }
        }
        .navigationTitle(isHomeSection ? "" : title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .hidesTabBarOnAppear()
        .logScreen("VideoGrid \(title)")
        .toolbar {
            if isHomeSection {
                ToolbarItem(placement: .navigationBarLeading) {
                    Text(title)
                        .font(.headline)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                        .layoutPriority(1)
                }
            }
            if isCustomizableGrid {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button { showingCoverSettings = true } label: {
                        Image(systemName: "slider.horizontal.3")
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel(Text("调整封面", tableName: "VideoCover"))
                }
            }
        }
        .onAppear {
            guard !didStartLoading else { return }
            didStartLoading = true
            load()
        }
    }

    private func applyHomeSectionFilters(_ filters: SearchFilterState) {
        guard isHomeSection, filters != viewModel.filters else { return }
        viewModel.applyHomeSectionFilters(filters)
    }

    private func retryLoad() {
        if isHomeSection {
            viewModel.load()
        } else {
            load()
        }
    }

    private func load() {
        switch mode {
        case .artist(let artistName):
            viewModel.searchArtist(artistName)
        case .subscribedArtist(let artistName):
            viewModel.searchSubscribedArtist(artistName)
        case .keyword(let keyword):
            viewModel.search(keyword: keyword, recordHistory: false)
        case .homeSection(let request):
            viewModel.openHomeSection(request, catalog: SearchOptionCatalog.shared)
        }
    }

    @ViewBuilder
    private func content(containerWidth: CGFloat, isMarqueePaused: Bool) -> some View {
        switch viewModel.state {
        case .idle, .loading:
            VStack {
                Spacer()
                ProgressView()
                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            VStack(spacing: 12) {
                Image(systemName: "wifi.exclamationmark")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("加载失败")
                    .font(.headline)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试") {
                    retryLoad()
                }
                .buttonStyle(.borderedProminent)
                CloudflareVerifyButton(errorMessage: message)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let snapshot), .loadingMore(let snapshot):
            grid(
                snapshot: snapshot,
                containerWidth: containerWidth,
                isMarqueePaused: isMarqueePaused
            )
        }
    }

    private func grid(
        snapshot: SearchScreenSnapshot,
        containerWidth: CGFloat,
        isMarqueePaused: Bool
    ) -> some View {
        ScrollView {
            if snapshot.results.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "tray")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text("没有找到相关视频。")
                        .foregroundStyle(.secondary)
                }
                .padding(.top, 80)
                .frame(maxWidth: .infinity)
            } else {
                LazyVGrid(
                    columns: gridColumns(containerWidth: containerWidth),
                    alignment: .leading,
                    spacing: 12
                ) {
                    ForEach(snapshot.results) { video in
                        NavigationLink {
                            VideoDetailView(
                                videoCode: video.videoCode,
                                videoFeature: videoFeature,
                                commentFeature: commentFeature
                            )
                        } label: {
                            SearchVideoCard(
                                video: video,
                                coverLayout: coverLayout,
                                customAspectRatio: customCoverRatio,
                                resizeWidth: resizeWidth(containerWidth: containerWidth),
                                isMarqueePaused: isMarqueePaused
                            )
                        }
                        .buttonStyle(.plain)
                        .onAppear {
                            viewModel.loadMoreIfNeeded(currentItemID: video.id)
                        }
                    }
                }
                .padding(16)

                PaginationFooterView(
                    isLoadingMore: {
                        if case .loadingMore = viewModel.state { return true }
                        return false
                    }(),
                    hasNext: snapshot.hasNext,
                    loadMoreError: snapshot.loadMoreError,
                    isEmpty: snapshot.results.isEmpty,
                    onRetry: {
                        viewModel.loadMoreIfNeeded(currentItemID: snapshot.results.last?.id)
                    }
                )
                .padding(.bottom, 24)
            }
        }
        .refreshable {
            await viewModel.refresh()
        }
    }

    private var coverLayout: VideoCoverLayout {
        guard case .homeSection(let request) = mode,
              request.sectionKey == "ecchiAnime",
              !AppDomain.isAVSite else {
            return .landscape
        }
        return .hanimePortrait
    }

    private var isHomeSection: Bool {
        if case .homeSection = mode { return true }
        return false
    }

    private var isArtistPage: Bool {
        switch mode {
        case .artist, .subscribedArtist: true
        case .keyword, .homeSection: false
        }
    }

    private var isTagPage: Bool {
        if case .keyword = mode { return true }
        return false
    }

    private var isCustomizableGrid: Bool {
        isHomeSection || isArtistPage || isTagPage
    }

    private var coverSettingsScope: VideoCoverScope {
        if isTagPage { return .tagResults }
        return isArtistPage ? .artist : .homeSection
    }

    private var usesPhonePortraitGrid: Bool {
        coverLayout == .hanimePortrait && UIDevice.current.userInterfaceIdiom == .phone
    }

    private var customCoverRatio: CGFloat? {
        let storedRatio: Double
        if isArtistPage {
            storedRatio = storedArtistCoverRatio
        } else if isHomeSection {
            storedRatio = storedCoverRatio
        } else if isTagPage {
            storedRatio = storedTagCoverRatio
        } else {
            return nil
        }
        guard VideoCoverSizing.isCustomized(storedRatio) else { return nil }
        return VideoCoverSizing.aspectRatio(
            storedRatio: storedRatio,
            originalRatio: coverLayout.aspectRatio
        )
    }

    private var gridColumnSpacing: CGFloat {
        usesPhonePortraitGrid ? 10 : VideoCoverSizing.gridSpacing
    }

    private func originalCoverWidth(containerWidth: CGFloat) -> CGFloat {
        if isHomeSection || isTagPage {
            return VideoCoverSizing.gridCoverWidth(
                columnCount: isTagPage ? storedTagColumnCount : storedColumnCount,
                containerWidth: containerWidth,
                spacing: gridColumnSpacing
            )
        }
        if isArtistPage, storedArtistGridColumnCount > VideoCoverSizing.automaticGridColumnCount {
            return VideoCoverSizing.originalGridCoverWidth(
                containerWidth: containerWidth,
                columnCount: storedArtistGridColumnCount,
                spacing: VideoCoverSizing.gridSpacing
            )
        }
        return VideoCoverSizing.originalGridCoverWidth(
            containerWidth: containerWidth,
            phonePortrait: usesPhonePortraitGrid
        )
    }

    private func effectiveCoverWidth(containerWidth: CGFloat) -> CGFloat {
        originalCoverWidth(containerWidth: containerWidth)
    }

    private func resizeWidth(containerWidth: CGFloat) -> CGFloat {
        if isArtistPage {
            return VideoCoverSizing.imageResizeWidth(
                coverWidth: originalCoverWidth(containerWidth: containerWidth),
                ratio: customCoverRatio ?? coverLayout.aspectRatio,
                originalRatio: coverLayout.aspectRatio
            )
        }
        guard isHomeSection || isTagPage else { return 172 }
        return VideoCoverSizing.imageResizeWidth(
            coverWidth: effectiveCoverWidth(containerWidth: containerWidth),
            ratio: customCoverRatio ?? coverLayout.aspectRatio,
            originalRatio: coverLayout.aspectRatio
        )
    }

    private func gridColumns(containerWidth: CGFloat) -> [GridItem] {
        if isHomeSection || isTagPage {
            return VideoCoverSizing.gridColumns(
                columnCount: isTagPage ? storedTagColumnCount : storedColumnCount,
                containerWidth: containerWidth,
                spacing: gridColumnSpacing
            )
        }
        if isArtistPage, storedArtistGridColumnCount > VideoCoverSizing.automaticGridColumnCount {
            return VideoCoverSizing.flexibleGridColumns(
                columnCount: Int(storedArtistGridColumnCount),
                spacing: VideoCoverSizing.gridSpacing
            )
        }
        if isArtistPage {
            return [GridItem(.adaptive(minimum: 160), spacing: VideoCoverSizing.gridSpacing)]
        }
        if usesPhonePortraitGrid {
            return Array(
                repeating: GridItem(.flexible(minimum: 0), spacing: 10),
                count: 3
            )
        }
        return [GridItem(.adaptive(minimum: 160), spacing: 12)]
    }
}

/// Grid-style card for `SearchVideoRow`. Matches the home-page card
/// layout: duration + view count overlaid on the cover, title below,
/// then a footer row with artist (left, auto-scrolls when too long) +
/// upload time (right). Same shape is used by the related-videos grid
/// on the video detail page so all the "tap a tile to play" surfaces
/// read as one family.
struct SearchVideoCard: View {
    let video: SearchVideoRow
    var coverLayout: VideoCoverLayout = .landscape
    var customAspectRatio: CGFloat? = nil
    var resizeWidth: CGFloat = 172
    var isMarqueePaused: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VideoCardCover(
                urlString: video.coverUrl,
                resizeWidth: resizeWidth,
                layout: coverLayout,
                aspectRatio: customAspectRatio
            ) {
                VStack(spacing: 0) {
                    Spacer()
                    LinearGradient(
                        colors: [.clear, Color(.secondarySystemBackground).opacity(0.94)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                    .frame(height: 36)
                    .overlay(alignment: .bottom) {
                        HStack(spacing: 5) {
                            if let views = video.views, !views.isEmpty {
                                Label(views, systemImage: "play.circle")
                            }
                            if let reviews = video.reviews, !reviews.isEmpty {
                                Label(reviews, systemImage: "hand.thumbsup")
                            }
                            Spacer(minLength: 8)
                            if let duration = video.duration, !duration.isEmpty {
                                Label(duration, systemImage: "clock")
                            }
                        }
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .padding(.horizontal, 7)
                        .padding(.bottom, 5)
                    }
                }
            }

            Group {
                if #available(iOS 17.0, *) {
                    Text(video.title)
                        .lineLimit(2, reservesSpace: true)
                } else {
                    Text(video.title)
                        .lineLimit(2)
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 38, alignment: .topLeading)

            HStack(spacing: 6) {
                if case .landscape = coverLayout {
                    MarqueeText(text: video.artistLabel, isPaused: isMarqueePaused)
                } else {
                    Spacer(minLength: 0)
                }
                if let uploadTime = video.uploadTime, !uploadTime.isEmpty {
                    Text(uploadTime)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .layoutPriority(1)
                }
            }
            .frame(height: 17)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .videoCardSurface()
    }
}

private extension SearchVideoRow {
    var artistLabel: String {
        guard let artist, !artist.isEmpty else {
            return String(localized: "common.artist")
        }
        return artist
    }
}
