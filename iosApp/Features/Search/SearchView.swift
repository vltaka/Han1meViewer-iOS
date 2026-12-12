import SwiftUI
import UIKit
import Han1meShared

struct SearchView: View {
    @State private var listRowContentWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .body) private var listMinimumTextWidth: CGFloat = VideoCoverSizing.listMinimumTextWidth
    @State private var keyword = ""
    @State private var isShowingFilters = false
    @State private var isShowingDisplaySettings = false
    @AppStorage("search_results_layout") private var resultsLayout = "list"
    @AppStorage("search_results_grid_columns") private var storedGridColumns = 3
    @AppStorage("search_results_list_cover_width") private var storedListCoverWidth = 96.0
    @State private var catalog = SearchOptionCatalog.empty
    @StateObject private var viewModel: SearchViewModel
    @Binding private var launchRequest: SearchLaunchRequest?
    private let videoFeature: VideoFeature
    private let commentFeature: CommentFeature

    init(environment: SharedAppEnvironment, launchRequest: Binding<SearchLaunchRequest?> = .constant(nil)) {
        self.videoFeature = environment.videoFeature()
        self.commentFeature = environment.commentFeature()
        _launchRequest = launchRequest
        _viewModel = StateObject(wrappedValue: SearchViewModel(searchFeature: environment.searchFeature()))
    }

    var body: some View {
        CompatibleNavigationStack {
            GeometryReader { container in
                content(containerWidth: container.size.width)
                    .onPreferenceChange(ListCoverRowWidthPreferenceKey.self) { listRowContentWidth = $0 }
                    .sheet(isPresented: $isShowingDisplaySettings) {
                        displaySettings(containerWidth: container.size.width)
                    }
            }
            .navigationTitle("搜索")
            .logScreen("Search")
            .searchable(
                text: $keyword,
                placement: .automatic,
                prompt: "搜索影片、标签或作者"
            )
            .onSubmit(of: .search) {
                let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty || viewModel.filters.activeCount > 0 else { return }
                viewModel.search(keyword: keyword)
            }
            .background(SearchTextFieldReturnKeyEnabler())
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    resultsDisplayMenu
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        isShowingFilters = true
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                            .frame(width: 44, height: 44)
                            .foregroundStyle(viewModel.filters.activeCount > 0 ? Color.accentColor : Color.primary)
                    }
                    .tint(viewModel.filters.activeCount > 0 ? Color.accentColor : Color.primary)
                }
            }
            .onAppear {
                viewModel.loadHistoryIfNeeded()
                consumeLaunchRequestIfNeeded()
            }
            .task {
                await loadCatalogIfNeeded()
                consumeLaunchRequestIfNeeded()
            }
            .onValueChange(of: launchRequest?.id) { _ in
                consumeLaunchRequestIfNeeded()
            }
            .onValueChange(of: catalog.isLoaded) { _ in
                consumeLaunchRequestIfNeeded()
            }
            .sheet(isPresented: $isShowingFilters) {
                SearchFilterSheet(
                    catalog: catalog,
                    initialFilters: viewModel.filters,
                    onApply: { filters in
                        viewModel.search(keyword: keyword, filters: filters)
                    },
                    onReset: {
                        viewModel.resetFilters()
                    }
                )
                .presentationDragIndicator(.visible)
            }
        }
    }

    @ViewBuilder
    private func content(containerWidth: CGFloat) -> some View {
        switch viewModel.state {
        case .idle:
            idleContent
        case .loading:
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
                Text("搜索失败")
                    .font(.headline)
                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试") {
                    viewModel.search(keyword: keyword)
                }
                .buttonStyle(.borderedProminent)
                CloudflareVerifyButton(errorMessage: message)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let snapshot), .loadingMore(let snapshot):
            if isGridLayout {
                resultGrid(snapshot: snapshot, containerWidth: containerWidth)
            } else {
                resultList(snapshot: snapshot, containerWidth: containerWidth)
            }
        }
    }

    private var idleContent: some View {
        Group {
            if viewModel.history.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 36, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Text("暂无搜索历史")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(.systemBackground))
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text("搜索历史")
                                .font(.title2.weight(.bold))
                            Spacer()
                            Button("清空") {
                                viewModel.clearHistory()
                            }
                            .font(.caption)
                        }

                        VStack(spacing: 0) {
                            ForEach(viewModel.history) { item in
                                Button {
                                    Task {
                                        await loadCatalogIfNeeded()
                                        keyword = item.keyword
                                        viewModel.restoreFromHistory(item, catalog: catalog)
                                    }
                                } label: {
                                    HStack {
                                        Image(systemName: "clock.arrow.circlepath")
                                            .foregroundStyle(.secondary)
                                        VStack(alignment: .leading, spacing: 3) {
                                            Text(item.title)
                                                .font(.body)
                                                .foregroundStyle(.primary)

                                            if item.hasKeyword && item.hasFilterSummary {
                                                Text(item.filterSummary)
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(.vertical, 13)
                                }
                                if item.id != viewModel.history.last?.id {
                                    Divider()
                                        .padding(.leading, 28)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.vertical, 18)
                }
                .background(Color(.systemBackground))
            }
        }
    }

    private func consumeLaunchRequestIfNeeded() {
        guard let request = launchRequest else {
            return
        }
        guard catalog.isLoaded else {
            return
        }
        keyword = ""
        if let requestKeyword = request.keyword {
            keyword = requestKeyword
            viewModel.search(keyword: requestKeyword, recordHistory: false)
        } else {
            viewModel.openHomeSection(request, catalog: catalog)
        }
        launchRequest = nil
    }

    private func loadCatalogIfNeeded() async {
        guard !catalog.isLoaded else {
            return
        }
        catalog = await Task.detached(priority: .utility) {
            SearchOptionCatalog()
        }.value
    }

    private func resultList(snapshot: SearchScreenSnapshot, containerWidth: CGFloat) -> some View {
        let coverWidth = listCoverWidth(containerWidth: containerWidth)
        let resizeWidth = VideoCoverSizing.imageResizeWidth(
            coverWidth: coverWidth,
            ratio: resultCoverLayout.aspectRatio,
            originalRatio: VideoCoverLayout.landscape.aspectRatio
        )
        return List {
            Section {
                if snapshot.results.isEmpty {
                    Text("没有找到结果。")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(snapshot.results) { video in
                        NavigationLink {
                            VideoDetailView(
                                videoCode: video.videoCode,
                                videoFeature: videoFeature,
                                commentFeature: commentFeature
                            )
                        } label: {
                            SearchResultRow(
                                video: video,
                                coverLayout: resultCoverLayout,
                                coverWidth: coverWidth,
                                resizeWidth: resizeWidth
                            )
                        }
                        .onAppear {
                            guard video.id == snapshot.results.last?.id else { return }
                            viewModel.loadMoreIfNeeded(currentItemID: video.id)
                        }
                    }
                    searchFooter(snapshot: snapshot)
                }
            } header: {
                resultsHeader
            }
        }
        .refreshable {
            // Keep visible results while refreshing; changing only the layout
            // or its dimensions must never restart the search or pagination.
            await viewModel.refresh()
        }
        .listStyle(.insetGrouped)
    }

    private func resultGrid(snapshot: SearchScreenSnapshot, containerWidth: CGFloat) -> some View {
        let count = effectiveGridColumns(containerWidth: containerWidth)
        let coverWidth = gridCoverWidth(containerWidth: containerWidth, columns: count)
        return ScrollView {
            // Keep the grid and pagination footer lazy inside the viewport,
            // rather than measuring one large grid as a single List row.
            LazyVStack(alignment: .leading, spacing: 12) {
                resultsHeader
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                if snapshot.results.isEmpty {
                    Text("没有找到结果。")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 20)
                } else {
                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 12, alignment: .top), count: count),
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
                                    coverLayout: resultCoverLayout,
                                    resizeWidth: min(1024, max(128, (coverWidth / 64).rounded(.up) * 64)),
                                    isMarqueePaused: isShowingFilters || isShowingDisplaySettings
                                )
                            }
                            .buttonStyle(.plain)
                            .onAppear {
                                guard video.id == snapshot.results.last?.id else { return }
                                viewModel.loadMoreIfNeeded(currentItemID: video.id)
                            }
                        }
                    }
                    searchFooter(snapshot: snapshot)
                }
            }
            .padding(16)
        }
        .background(Color(.systemGroupedBackground))
        .refreshable {
            await viewModel.refresh()
        }
    }

    private var resultsHeader: some View {
        HStack {
            Text("结果")
            Spacer()
            Button {
                keyword = ""
                viewModel.showHistory()
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(.subheadline.weight(.semibold))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("返回搜索历史")
            .foregroundStyle(.secondary)
        }
        .textCase(nil)
    }

    private var resultsDisplayMenu: some View {
        Menu {
            Picker("显示方式", selection: $resultsLayout) {
                Text("列表").tag("list")
                Text("网格").tag("grid")
            }
            Button {
                isShowingDisplaySettings = true
            } label: {
                Label(isGridLayout ? "调整列数" : "调整封面大小", systemImage: "slider.horizontal.3")
            }
        } label: {
            Image(systemName: isGridLayout ? "square.grid.2x2" : "list.bullet")
                .frame(width: 44, height: 44)
        }
        .accessibilityLabel(Text("搜索结果显示设置"))
    }

    private func displaySettings(containerWidth: CGFloat) -> some View {
        return CompatibleNavigationStack {
            Form {
                Section {
                    Picker("显示方式", selection: $resultsLayout) {
                        Text("列表").tag("list")
                        Text("网格").tag("grid")
                    }
                    .pickerStyle(.segmented)
                }
                if isGridLayout {
                    Section {
                        Stepper(
                            value: gridColumnsBinding(containerWidth: containerWidth),
                            in: 1...maximumGridColumns(containerWidth: containerWidth)
                        ) {
                            HStack {
                                Text("网格列数")
                                Spacer()
                                Text("\(effectiveGridColumns(containerWidth: containerWidth))")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    } footer: {
                        Text("列数按当前窗口宽度适配，窄屏会自动减少列数。")
                    }
                } else {
                    Section {
                        ListCoverWidthControl(
                            title: "封面大小",
                            value: listCoverWidthBinding,
                            effectiveWidth: listCoverWidth(containerWidth: containerWidth),
                            maximumWidth: maximumListCoverWidth(containerWidth: containerWidth),
                            step: 1
                        )
                    } footer: {
                        Text("封面和行高同步调整，图片保持原比例；当前窗口空间不足时只临时缩小显示，不会改写偏好。")
                    }
                }
                Section {
                    Button("恢复默认") {
                        resultsLayout = "list"
                        storedGridColumns = 3
                        storedListCoverWidth = 96
                    }
                } footer: {
                    Text("仅保存搜索结果页的显示偏好，不影响其他页面。")
                }
            }
            .navigationTitle("搜索结果显示")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { isShowingDisplaySettings = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var isGridLayout: Bool { resultsLayout == "grid" }

    private var resultCoverLayout: VideoCoverLayout {
        viewModel.filters.isHanimeOnly ? .hanimePortrait : .landscape
    }

    private func maximumGridColumns(containerWidth: CGFloat) -> Int {
        let available = max(1, containerWidth - 32)
        // Reserve enough width for a usable cover, metadata and card padding.
        return min(9, max(1, Int((available + 12) / (88 + 12))))
    }

    private func effectiveGridColumns(containerWidth: CGFloat) -> Int {
        min(maximumGridColumns(containerWidth: containerWidth), max(1, storedGridColumns))
    }

    private func gridColumnsBinding(containerWidth: CGFloat) -> Binding<Int> {
        Binding(
            get: { effectiveGridColumns(containerWidth: containerWidth) },
            set: { storedGridColumns = min(maximumGridColumns(containerWidth: containerWidth), max(1, $0)) }
        )
    }

    private func gridCoverWidth(containerWidth: CGFloat, columns: Int) -> CGFloat {
        let available = max(1, containerWidth - 32 - CGFloat(columns - 1) * 12)
        return max(1, available / CGFloat(columns) - 16)
    }

    private var listCoverWidthBinding: Binding<Double> {
        Binding(
            get: { VideoCoverSizing.normalizedPreferredListCoverWidth(storedListCoverWidth) },
            set: { storedListCoverWidth = VideoCoverSizing.normalizedPreferredListCoverWidth($0) }
        )
    }

    private var preferredListCoverWidth: Double {
        VideoCoverSizing.normalizedPreferredListCoverWidth(storedListCoverWidth)
    }

    private func maximumListCoverWidth(containerWidth: CGFloat) -> CGFloat {
        VideoCoverSizing.maximumEffectiveListCoverWidth(
            containerWidth: containerWidth,
            measuredRowWidth: listRowContentWidth,
            horizontalInsets: 100,
            minimumTextWidth: listMinimumTextWidth
        )
    }

    private func listCoverWidth(containerWidth: CGFloat) -> CGFloat {
        VideoCoverSizing.effectiveListCoverWidth(
            storedWidth: storedListCoverWidth,
            containerWidth: containerWidth,
            measuredRowWidth: listRowContentWidth,
            horizontalInsets: 100,
            minimumTextWidth: listMinimumTextWidth
        )
    }

    @ViewBuilder
    private func searchFooter(snapshot: SearchScreenSnapshot) -> some View {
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
    }

}
