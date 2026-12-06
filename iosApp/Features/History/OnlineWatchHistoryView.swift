import SwiftUI
import Han1meShared

struct OnlineWatchHistoryView: View {
    @StateObject private var viewModel: OnlineWatchHistoryViewModel
    private let videoFeature: VideoFeature
    private let commentFeature: CommentFeature
    private let hideTabBarWhenShown: Bool
    @AppStorage("mine.online-history.layout") private var layout = "list"
    @AppStorage("mine.online-history.columns") private var storedGridColumns = 3
    @AppStorage("mine.online-history.list-cover-width") private var storedListCoverWidth = 96.0
    @State private var listRowContentWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .body) private var listMinimumTextWidth: CGFloat = VideoCoverSizing.listMinimumTextWidth
    @State private var showingDisplaySettings = false

    init(environment: SharedAppEnvironment, hideTabBarWhenShown: Bool = true) {
        self.hideTabBarWhenShown = hideTabBarWhenShown
        self.videoFeature = environment.videoFeature()
        self.commentFeature = environment.commentFeature()
        _viewModel = StateObject(
            wrappedValue: OnlineWatchHistoryViewModel(feature: environment.onlineWatchHistoryFeature())
        )
    }

    var body: some View {
        GeometryReader { container in
            content(containerWidth: container.size.width)
                .onPreferenceChange(ListCoverRowWidthPreferenceKey.self) { listRowContentWidth = $0 }
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        displayMenu
                    }
                }
                .sheet(isPresented: $showingDisplaySettings) {
                    displaySettings(containerWidth: container.size.width)
                }
        }
        .navigationTitle(hideTabBarWhenShown ? "在线历史" : "")
        .navigationBarTitleDisplayMode(hideTabBarWhenShown ? .large : .inline)
        .hidesTabBarOnAppear(hideTabBarWhenShown)
        .task {
            viewModel.loadIfNeeded()
        }
        .onAppear {
            Task { await viewModel.refreshIfHistoryChanged() }
        }
        .onReceive(NotificationCenter.default.publisher(for: VideoLibraryChangeNotification.onlineWatchHistory)) { notification in
            if let source = notification.object as? OnlineWatchHistoryViewModel, source === viewModel { return }
            Task { await viewModel.refreshIfHistoryChanged() }
        }
        .onDisappear {
            if hideTabBarWhenShown { viewModel.cancelLoading() }
        }
        .alert("操作失败", isPresented: actionErrorBinding) {
            Button("好", role: .cancel) {
                viewModel.actionErrorMessage = nil
            }
        } message: {
            Text(viewModel.actionErrorMessage ?? "")
        }
    }

    private func content(containerWidth: CGFloat) -> some View {
        VStack(spacing: 0) {
            Picker("排序", selection: sortBinding) {
                ForEach(OnlineWatchHistoryViewModel.SortMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.top, hideTabBarWhenShown ? 8 : 0)
            .padding(.bottom, 8)
            .background(Color(.systemGroupedBackground))

            historyContent(containerWidth: containerWidth)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private func historyContent(containerWidth: CGFloat) -> some View {
        switch viewModel.state {
        case .idle, .loading:
            List {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 40)
                    .listRowSeparator(.hidden)
            }
            .listStyle(.insetGrouped)
            .refreshable {
                await viewModel.refresh()
            }
        case .failed(let message):
            List {
                Section {
                    VStack(spacing: 12) {
                        Image(systemName: "clock.badge.exclamationmark")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text("在线历史加载失败")
                            .font(.headline)
                        Text(message)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button("重试") {
                            viewModel.load()
                        }
                        .buttonStyle(.borderedProminent)
                        CloudflareVerifyButton(errorMessage: message)
                    }
                    .padding(24)
                    .frame(maxWidth: .infinity)
                    .listRowSeparator(.hidden)
                }
            }
            .listStyle(.insetGrouped)
            .refreshable {
                await viewModel.refresh()
            }
        case .loaded(let snapshot):
            snapshotContent(snapshot, isLoadingMore: false, containerWidth: containerWidth)
        case .loadingMore(let snapshot):
            snapshotContent(snapshot, isLoadingMore: true, containerWidth: containerWidth)
        }
    }

    @ViewBuilder
    private func snapshotContent(
        _ snapshot: OnlineWatchHistoryScreenSnapshot,
        isLoadingMore: Bool,
        containerWidth: CGFloat
    ) -> some View {
        if layout == "grid" {
            grid(snapshot: snapshot, isLoadingMore: isLoadingMore, containerWidth: containerWidth)
        } else {
            list(snapshot: snapshot, isLoadingMore: isLoadingMore, containerWidth: containerWidth)
        }
    }

    private func list(
        snapshot: OnlineWatchHistoryScreenSnapshot,
        isLoadingMore: Bool,
        containerWidth: CGFloat
    ) -> some View {
        let coverWidth = effectiveListCoverWidth(containerWidth)
        let coverResizeWidth = VideoCoverSizing.imageResizeWidth(
            coverWidth: coverWidth,
            ratio: VideoCoverLayout.landscape.aspectRatio,
            originalRatio: VideoCoverLayout.landscape.aspectRatio
        )
        return List {
            Section {
                if snapshot.videos.isEmpty {
                    Text("暂无在线历史。")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(snapshot.videos) { video in
                        NavigationLink {
                            videoDestination(video)
                        } label: {
                            OnlineWatchHistoryRowView(
                                video: video,
                                coverWidth: coverWidth,
                                resizeWidth: coverResizeWidth
                            )
                        }
                        .onAppear {
                            if video.id == snapshot.videos.last?.id {
                                viewModel.loadMoreIfNeeded(currentItemID: video.id)
                            }
                        }
                        .deleteDisabled(isLoadingMore)
                    }
                    .onDelete(perform: viewModel.delete)
                    footer(snapshot: snapshot, isLoadingMore: isLoadingMore)
                }
            }
        }
        .listStyle(.insetGrouped)
        .refreshable {
            await viewModel.refresh()
        }
    }

    private func grid(
        snapshot: OnlineWatchHistoryScreenSnapshot,
        isLoadingMore: Bool,
        containerWidth: CGFloat
    ) -> some View {
        let count = effectiveGridColumns(containerWidth)
        let coverWidth = gridCoverWidth(containerWidth: containerWidth, columns: count)
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if snapshot.videos.isEmpty {
                    Text("暂无在线历史。")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 20)
                } else {
                    LazyVGrid(
                        columns: Array(
                            repeating: GridItem(.flexible(minimum: 0), spacing: 12, alignment: .top),
                            count: count
                        ),
                        alignment: .leading,
                        spacing: 12
                    ) {
                        ForEach(snapshot.videos) { video in
                            NavigationLink {
                                videoDestination(video)
                            } label: {
                                OnlineWatchHistoryGridCard(video: video, coverWidth: coverWidth)
                            }
                            .buttonStyle(.plain)
                            .contextMenu {
                                Button(role: .destructive) {
                                    delete(video: video)
                                } label: {
                                    Label("删除", systemImage: "trash")
                                }
                                .disabled(isLoadingMore)
                            }
                            .onAppear {
                                if video.id == snapshot.videos.last?.id {
                                    viewModel.loadMoreIfNeeded(currentItemID: video.id)
                                }
                            }
                        }
                    }
                    footer(snapshot: snapshot, isLoadingMore: isLoadingMore)
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .refreshable {
            await viewModel.refresh()
        }
    }

    private var displayMenu: some View {
        Menu {
            Picker("显示方式", selection: $layout) {
                Text("列表").tag("list")
                Text("网格").tag("grid")
            }
            Button {
                showingDisplaySettings = true
            } label: {
                Label(layout == "grid" ? "列数" : "封面大小", systemImage: "slider.horizontal.3")
            }
        } label: {
            Image(systemName: layout == "grid" ? "square.grid.2x2" : "list.bullet")
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel(Text("显示方式"))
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
                }

                if layout == "grid" {
                    Section {
                        Stepper(value: gridColumnsBinding, in: 1...9) {
                            HStack {
                                Text("列数")
                                Spacer()
                                Text(verbatim: "\(preferredGridColumns) → \(effectiveGridColumns(containerWidth))")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } footer: {
                        Text("窗口限幅只影响当前显示，不会修改已保存的偏好。")
                    }
                } else {
                    Section {
                        ListCoverWidthControl(
                            title: "封面大小",
                            value: listCoverWidthBinding,
                            effectiveWidth: effectiveListCoverWidth(containerWidth),
                            maximumWidth: maximumListCoverWidth(containerWidth),
                            step: 4
                        )
                    } footer: {
                        Text("窗口限幅只影响当前显示，不会修改已保存的偏好。")
                    }
                }
            }
            .navigationTitle("显示方式")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        showingDisplaySettings = false
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var sortBinding: Binding<OnlineWatchHistoryViewModel.SortMode> {
        Binding(
            get: { viewModel.sortMode },
            set: { viewModel.changeSortMode($0) }
        )
    }

    private var preferredGridColumns: Int {
        min(9, max(1, storedGridColumns))
    }

    private var gridColumnsBinding: Binding<Int> {
        Binding(
            get: { preferredGridColumns },
            set: { storedGridColumns = min(9, max(1, $0)) }
        )
    }

    private var preferredListCoverWidth: Double {
        VideoCoverSizing.normalizedPreferredListCoverWidth(storedListCoverWidth)
    }

    private var listCoverWidthBinding: Binding<Double> {
        Binding(
            get: { preferredListCoverWidth },
            set: { storedListCoverWidth = VideoCoverSizing.normalizedPreferredListCoverWidth($0) }
        )
    }

    private func maximumGridColumns(_ containerWidth: CGFloat) -> Int {
        let safeWidth = containerWidth.isFinite ? max(1, containerWidth) : 320
        let availableWidth = max(1, safeWidth - 32)
        return min(9, max(1, Int((availableWidth + 12) / 100)))
    }

    private func effectiveGridColumns(_ containerWidth: CGFloat) -> Int {
        min(maximumGridColumns(containerWidth), preferredGridColumns)
    }

    private func gridCoverWidth(containerWidth: CGFloat, columns: Int) -> CGFloat {
        let safeWidth = containerWidth.isFinite ? max(1, containerWidth) : 320
        let availableWidth = max(1, safeWidth - 32 - CGFloat(columns - 1) * 12)
        let cardWidth = availableWidth / CGFloat(columns)
        return max(1, cardWidth - 16)
    }

    private func maximumListCoverWidth(_ containerWidth: CGFloat) -> CGFloat {
        VideoCoverSizing.maximumEffectiveListCoverWidth(
            containerWidth: containerWidth,
            measuredRowWidth: listRowContentWidth,
            horizontalInsets: 84,
            minimumTextWidth: listMinimumTextWidth
        )
    }

    private func effectiveListCoverWidth(_ containerWidth: CGFloat) -> CGFloat {
        VideoCoverSizing.effectiveListCoverWidth(
            storedWidth: storedListCoverWidth,
            containerWidth: containerWidth,
            measuredRowWidth: listRowContentWidth,
            horizontalInsets: 84,
            minimumTextWidth: listMinimumTextWidth
        )
    }

    private var actionErrorBinding: Binding<Bool> {
        Binding(
            get: { viewModel.actionErrorMessage != nil },
            set: { isPresented in
                if !isPresented {
                    viewModel.actionErrorMessage = nil
                }
            }
        )
    }

    private func videoDestination(_ video: OnlineWatchHistoryRow) -> some View {
        VideoDetailView(
            videoCode: video.videoCode,
            videoFeature: videoFeature,
            commentFeature: commentFeature
        )
    }

    private func delete(video: OnlineWatchHistoryRow) {
        guard case .loaded(let currentSnapshot) = viewModel.state,
              let index = currentSnapshot.videos.firstIndex(where: { $0.id == video.id }) else {
            return
        }
        viewModel.delete(at: IndexSet(integer: index))
    }

    @ViewBuilder
    private func footer(snapshot: OnlineWatchHistoryScreenSnapshot, isLoadingMore: Bool) -> some View {
        PaginationFooterView(
            isLoadingMore: isLoadingMore,
            hasNext: snapshot.hasNext,
            loadMoreError: snapshot.loadMoreError,
            isEmpty: snapshot.videos.isEmpty,
            onRetry: {
                viewModel.loadMoreIfNeeded(currentItemID: snapshot.videos.last?.id)
            }
        )
    }
}

private struct OnlineWatchHistoryRowView: View {
    let video: OnlineWatchHistoryRow
    let coverWidth: CGFloat
    let resizeWidth: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            CachedRemoteImage(urlString: video.coverUrl, resizeWidth: resizeWidth)
                .frame(width: coverWidth, height: coverWidth * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: 6))

            VStack(alignment: .leading, spacing: 4) {
                Text(video.title)
                    .lineLimit(2)
                if !video.metadata.isEmpty {
                    Text(video.metadata)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
            }
        }
        .measureListCoverRowWidth()
        .padding(.vertical, 4)
    }
}

private struct OnlineWatchHistoryGridCard: View {
    let video: OnlineWatchHistoryRow
    let coverWidth: CGFloat

    private var coverResizeWidth: CGFloat {
        min(1024, max(128, (coverWidth / 64).rounded(.up) * 64))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            CachedRemoteImage(urlString: video.coverUrl, resizeWidth: coverResizeWidth)
                .frame(width: coverWidth, height: coverWidth * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            Text(video.title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 38, alignment: .topLeading)
            if !video.metadata.isEmpty {
                Text(video.metadata)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .videoCardSurface()
    }
}
