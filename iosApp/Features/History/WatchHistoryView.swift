import SwiftUI
import Han1meShared

struct WatchHistoryView: View {
    @StateObject private var viewModel: WatchHistoryViewModel
    private let videoFeature: VideoFeature
    private let commentFeature: CommentFeature
    @AppStorage("mine.local-history.layout") private var layout = "list"
    @AppStorage("mine.local-history.columns") private var gridColumnCount = 3
    @AppStorage("mine.local-history.list-cover-width") private var listCoverWidth = 96.0
    @State private var listRowContentWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .body) private var listMinimumTextWidth: CGFloat = VideoCoverSizing.listMinimumTextWidth
    @State private var showingDisplaySettings = false

    init(environment: SharedAppEnvironment) {
        self.videoFeature = environment.videoFeature()
        self.commentFeature = environment.commentFeature()
        _viewModel = StateObject(wrappedValue: WatchHistoryViewModel(watchHistoryFeature: environment.watchHistoryFeature()))
    }

    var body: some View {
        GeometryReader { container in
            content(containerWidth: container.size.width)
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
        .navigationTitle("观看历史")
        .hidesTabBarOnAppear()
        .refreshable { await viewModel.refresh() }
        .onAppear { viewModel.loadIfNeeded() }
        .onReceive(NotificationCenter.default.publisher(for: VideoLibraryChangeNotification.localWatchHistory)) { notification in
            if let source = notification.object as? WatchHistoryViewModel, source === viewModel { return }
            Task { await viewModel.refreshIfHistoryChanged() }
        }
    }

    @ViewBuilder
    private func content(containerWidth: CGFloat) -> some View {
        switch viewModel.state {
        case .idle, .loading:
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        case .failed(let message):
            VStack(spacing: 12) {
                Image(systemName: "clock.badge.exclamationmark")
                    .font(.largeTitle).foregroundStyle(.secondary)
                Text("历史记录加载失败").font(.headline)
                Text(message)
                    .font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试") { viewModel.load() }.buttonStyle(.borderedProminent)
                CloudflareVerifyButton(errorMessage: message)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let snapshot):
            if snapshot.items.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.largeTitle).foregroundStyle(.secondary)
                    Text("暂无观看历史").font(.headline)
                    Text("打开视频详情后会自动记录到这里。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if layout == "grid" {
                grid(snapshot: snapshot, containerWidth: containerWidth)
            } else {
                let listCoverWidth = effectiveListWidth(containerWidth)
                List {
                    ForEach(snapshot.items) { item in
                        NavigationLink {
                            destination(item.videoCode)
                        } label: {
                            WatchHistoryRowView(item: item, coverWidth: listCoverWidth)
                        }
                    }
                    .onDelete { offsets in
                        offsets.map { snapshot.items[$0].videoCode }
                            .forEach { viewModel.delete(videoCode: $0) }
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
    }

    private func grid(snapshot: WatchHistoryScreenSnapshot, containerWidth: CGFloat) -> some View {
        let count = effectiveColumns(containerWidth)
        let width = max(1, (containerWidth - 32 - CGFloat(count - 1) * 12) / CGFloat(count) - 16)
        return ScrollView {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 12), count: count), spacing: 12) {
                ForEach(snapshot.items) { item in
                    NavigationLink {
                        destination(item.videoCode)
                    } label: {
                        WatchHistoryGridCard(item: item, resizeWidth: width)
                    }
                    .buttonStyle(.plain)
                    .contextMenu {
                        Button(role: .destructive) {
                            viewModel.delete(videoCode: item.videoCode)
                        } label: { Label("删除", systemImage: "trash") }
                    }
                }
            }
            .padding(16)
        }
        .background(Color(uiColor: .systemGroupedBackground))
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
                    Text("设置自动保存，仅影响本地历史；列数与封面大小会适配当前窗口。")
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

private struct WatchHistoryRowView: View {
    let item: WatchHistoryRow
    let coverWidth: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            CachedRemoteImage(urlString: item.coverUrl, resizeWidth: coverWidth)
                .frame(width: coverWidth, height: coverWidth * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).lineLimit(2)
                Text(item.watchedAtText).font(.caption).foregroundStyle(.secondary)
            }
        }
        .measureListCoverRowWidth()
        .padding(.vertical, 4)
    }
}

private struct WatchHistoryGridCard: View {
    let item: WatchHistoryRow
    let resizeWidth: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VideoCardCover(urlString: item.coverUrl, resizeWidth: resizeWidth, layout: .landscape)
            Text(item.title)
                .font(.subheadline.weight(.semibold)).lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 38, alignment: .topLeading)
            Text(item.watchedAtText)
                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .videoCardSurface()
    }
}
