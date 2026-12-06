import SwiftUI
import Han1meShared

struct UserVideoListView: View {
    @StateObject private var viewModel: UserVideoListViewModel
    private let title: String
    private let emptyMessage: String
    private let hideTabBarWhenShown: Bool
    private let observesFavoriteChanges: Bool
    private let videoFeature: VideoFeature
    private let commentFeature: CommentFeature
    @AppStorage private var layout: String
    @AppStorage private var gridColumnCount: Int
    @AppStorage private var listCoverWidth: Double
    @State private var listRowContentWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .body) private var listMinimumTextWidth: CGFloat = VideoCoverSizing.listMinimumTextWidth
    @State private var showingDisplaySettings = false

    init(
        title: String,
        emptyMessage: String,
        feature: UserVideoListFeature,
        environment: SharedAppEnvironment,
        persistenceKey: String,
        hideTabBarWhenShown: Bool = true
    ) {
        self.title = title
        self.emptyMessage = emptyMessage
        self.hideTabBarWhenShown = hideTabBarWhenShown
        self.observesFavoriteChanges = persistenceKey == "favorites"
        self.videoFeature = environment.videoFeature()
        self.commentFeature = environment.commentFeature()
        _viewModel = StateObject(wrappedValue: UserVideoListViewModel(feature: feature, postsFavoriteChange: persistenceKey == "favorites"))
        let key = "mine.video-list.\(persistenceKey)"
        _layout = AppStorage(wrappedValue: "list", "\(key).layout")
        _gridColumnCount = AppStorage(wrappedValue: 3, "\(key).columns")
        _listCoverWidth = AppStorage(wrappedValue: 96, "\(key).list-cover-width")
    }

    init(
        title: String,
        emptyMessage: String,
        feature: PlaylistVideoListFeature,
        environment: SharedAppEnvironment,
        persistenceKey: String? = nil,
        hideTabBarWhenShown: Bool = true
    ) {
        self.title = title
        self.emptyMessage = emptyMessage
        self.hideTabBarWhenShown = hideTabBarWhenShown
        self.observesFavoriteChanges = false
        self.videoFeature = environment.videoFeature()
        self.commentFeature = environment.commentFeature()
        _viewModel = StateObject(wrappedValue: UserVideoListViewModel(feature: feature))
        let key = "mine.playlist-contents.\(persistenceKey ?? title)"
        _layout = AppStorage(wrappedValue: "list", "\(key).layout")
        _gridColumnCount = AppStorage(wrappedValue: 3, "\(key).columns")
        _listCoverWidth = AppStorage(wrappedValue: 96, "\(key).list-cover-width")
    }

    var body: some View {
        GeometryReader { container in
            content(containerWidth: container.size.width)
                .onPreferenceChange(ListCoverRowWidthPreferenceKey.self) { listRowContentWidth = $0 }
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button { showingDisplaySettings = true } label: {
                            Image(systemName: "slider.horizontal.3")
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("显示设置")
                    }
                }
                .sheet(isPresented: $showingDisplaySettings) {
                    displaySettings(containerWidth: container.size.width)
                }
        }
        .navigationTitle(hideTabBarWhenShown ? title : "")
        .navigationBarTitleDisplayMode(hideTabBarWhenShown ? .large : .inline)
        .hidesTabBarOnAppear(hideTabBarWhenShown)
        .refreshable { await viewModel.refresh() }
        .task { viewModel.loadIfNeeded() }
        .onAppear {
            guard observesFavoriteChanges else { return }
            Task { await viewModel.refreshIfFavoriteListChanged() }
        }
        .onReceive(NotificationCenter.default.publisher(for: VideoLibraryChangeNotification.favorites)) { notification in
            guard observesFavoriteChanges else { return }
            if let source = notification.object as? UserVideoListViewModel, source === viewModel { return }
            Task { await viewModel.refreshIfFavoriteListChanged() }
        }
        .onDisappear {
            if hideTabBarWhenShown { viewModel.cancelLoading() }
        }
        .alert("操作失败", isPresented: actionErrorBinding) {
            Button("好", role: .cancel) { viewModel.actionErrorMessage = nil }
        } message: {
            Text(viewModel.actionErrorMessage ?? "")
        }
    }

    @ViewBuilder
    private func content(containerWidth: CGFloat) -> some View {
        switch viewModel.state {
        case .idle, .loading:
            VStack {
                Spacer()
                ProgressView()
                Spacer()
            }
        case .failed(let message):
            VStack(spacing: 12) {
                Image(systemName: "tray")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                Text("加载失败").font(.headline)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试") { viewModel.load() }
                    .buttonStyle(.borderedProminent)
                CloudflareVerifyButton(errorMessage: message)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let snapshot), .loadingMore(let snapshot):
            if snapshot.videos.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "tray")
                        .font(.largeTitle)
                        .foregroundStyle(.secondary)
                    Text(emptyMessage).font(.headline)
                    Text("登录后的网站列表会显示在这里。")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if layout == "grid" {
                grid(snapshot: snapshot, containerWidth: containerWidth)
            } else {
                List {
                    if let description = snapshot.listDescription, !description.isEmpty {
                        Section {
                            Text(description).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Section {
                        videoRows(snapshot: snapshot, containerWidth: containerWidth)
                        footer(snapshot: snapshot)
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
    }

    private func videoRows(snapshot: UserVideoListScreenSnapshot, containerWidth: CGFloat) -> some View {
        let coverWidth = effectiveListWidth(containerWidth)
        let deleteAction: ((IndexSet) -> Void)? = viewModel.canRemoveItems ? { offsets in
            viewModel.delete(at: offsets)
        } : nil

        return ForEach(snapshot.videos) { video in
            NavigationLink {
                destination(video.videoCode)
            } label: {
                UserVideoListRowView(video: video, coverWidth: coverWidth)
            }
            .onAppear { viewModel.loadMoreIfNeeded(currentItemID: video.id) }
            .deleteDisabled(viewModel.state.isLoading)
        }
        .onDelete(perform: deleteAction)
    }

    private func grid(snapshot: UserVideoListScreenSnapshot, containerWidth: CGFloat) -> some View {
        let count = effectiveColumns(containerWidth)
        let width = max(1, (containerWidth - 32 - CGFloat(count - 1) * 12) / CGFloat(count) - 16)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if let description = snapshot.listDescription, !description.isEmpty {
                    Text(description).font(.footnote).foregroundStyle(.secondary)
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 12), count: count), spacing: 12) {
                    ForEach(snapshot.videos) { video in
                        NavigationLink {
                            destination(video.videoCode)
                        } label: {
                            UserVideoListGridCard(video: video, resizeWidth: width)
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            if viewModel.canRemoveItems {
                                Button(role: .destructive) {
                                    deleteVideo(id: video.id)
                                } label: { Label("删除", systemImage: "trash") }
                                .disabled(viewModel.state.isLoading)
                            }
                        }
                        .onAppear {
                            if video.id == snapshot.videos.last?.id {
                                viewModel.loadMoreIfNeeded(currentItemID: video.id)
                            }
                        }
                    }
                }
                footer(snapshot: snapshot)
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private func deleteVideo(id: String) {
        // Resolve against the current snapshot when a context menu is used.
        guard case .loaded(let current) = viewModel.state,
              let index = current.videos.firstIndex(where: { $0.id == id }) else { return }
        viewModel.delete(at: IndexSet(integer: index))
    }

    private func destination(_ code: String) -> some View {
        VideoDetailView(videoCode: code, videoFeature: videoFeature, commentFeature: commentFeature)
    }

    private func maximumColumns(_ width: CGFloat) -> Int {
        max(1, min(9, Int(max(1, width - 20) / 132)))
    }

    private func effectiveColumns(_ width: CGFloat) -> Int {
        min(maximumColumns(width), max(1, gridColumnCount))
    }

    private func maximumListWidth(_ width: CGFloat) -> CGFloat {
        VideoCoverSizing.maximumEffectiveListCoverWidth(
            containerWidth: width,
            measuredRowWidth: listRowContentWidth,
            horizontalInsets: 84,
            minimumTextWidth: listMinimumTextWidth
        )
    }

    private func effectiveListWidth(_ width: CGFloat) -> CGFloat {
        VideoCoverSizing.effectiveListCoverWidth(
            storedWidth: listCoverWidth,
            containerWidth: width,
            measuredRowWidth: listRowContentWidth,
            horizontalInsets: 84,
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
                    Text("设置自动保存，仅影响当前列表；列数与封面大小会适配当前窗口。")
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

    private var actionErrorBinding: Binding<Bool> {
        Binding(
            get: { viewModel.actionErrorMessage != nil },
            set: { if !$0 { viewModel.actionErrorMessage = nil } }
        )
    }

    private func footer(snapshot: UserVideoListScreenSnapshot) -> some View {
        PaginationFooterView(
            isLoadingMore: {
                if case .loadingMore = viewModel.state { return true }
                return false
            }(),
            hasNext: snapshot.hasNext,
            loadMoreError: snapshot.loadMoreError,
            isEmpty: snapshot.videos.isEmpty,
            onRetry: { viewModel.loadMoreIfNeeded(currentItemID: snapshot.videos.last?.id) }
        )
    }
}

private struct UserVideoListRowView: View {
    let video: UserVideoListRow
    let coverWidth: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            CachedRemoteImage(urlString: video.coverUrl, resizeWidth: coverWidth)
                .frame(width: coverWidth, height: coverWidth * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 4) {
                Text(video.title).lineLimit(2)
                if !video.metadata.isEmpty {
                    Text(video.metadata).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
        }
        .measureListCoverRowWidth()
        .padding(.vertical, 4)
    }
}

private struct UserVideoListGridCard: View {
    let video: UserVideoListRow
    let resizeWidth: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VideoCardCover(urlString: video.coverUrl, resizeWidth: resizeWidth, layout: .landscape)
            Text(video.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 38, alignment: .topLeading)
            Text(video.metadata)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .frame(minHeight: 30, alignment: .topLeading)
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .videoCardSurface()
    }
}
