import SwiftUI
import Han1meShared

struct UserPlaylistView: View {
    @StateObject private var viewModel: UserPlaylistViewModel
    private let environment: SharedAppEnvironment
    @AppStorage("mine.playlist-directory.layout") private var layout = "list"
    @AppStorage("mine.playlist-directory.columns") private var gridColumnCount = 3
    @AppStorage("mine.playlist-directory.list-cover-width") private var listCoverWidth = 96.0
    @State private var listRowContentWidth: CGFloat = 0
    @ScaledMetric(relativeTo: .body) private var listMinimumTextWidth: CGFloat = VideoCoverSizing.listMinimumTextWidth
    @State private var showingDisplaySettings = false

    init(feature: UserPlaylistFeature, environment: SharedAppEnvironment) {
        self.environment = environment
        _viewModel = StateObject(wrappedValue: UserPlaylistViewModel(feature: feature))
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
        .navigationTitle("播放清单")
        .hidesTabBarOnAppear()
        .refreshable { await viewModel.refresh() }
        .task { viewModel.loadIfNeeded() }
        .onDisappear { viewModel.cancelLoading() }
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
                Image(systemName: "list.bullet.rectangle")
                    .font(.largeTitle).foregroundStyle(.secondary)
                Text("播放清单加载失败").font(.headline)
                Text(message)
                    .font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                Button("重试") { viewModel.load() }.buttonStyle(.borderedProminent)
                CloudflareVerifyButton(errorMessage: message)
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .loaded(let snapshot), .loadingMore(let snapshot):
            if snapshot.playlists.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: "list.bullet.rectangle")
                        .font(.largeTitle).foregroundStyle(.secondary)
                    Text("暂无播放清单").font(.headline)
                    Text("网站里的播放清单会显示在这里。")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if layout == "grid" {
                grid(snapshot: snapshot, containerWidth: containerWidth)
            } else {
                let listCoverWidth = effectiveListWidth(containerWidth)
                List {
                    Section {
                        ForEach(snapshot.playlists) { playlist in
                            NavigationLink {
                                destination(playlist)
                            } label: {
                                UserPlaylistRowView(playlist: playlist, coverWidth: listCoverWidth)
                            }
                            .onAppear { viewModel.loadMoreIfNeeded(currentItemID: playlist.id) }
                        }
                        footer(snapshot: snapshot)
                    }
                }
                .listStyle(.insetGrouped)
            }
        }
    }

    private func grid(snapshot: UserPlaylistScreenSnapshot, containerWidth: CGFloat) -> some View {
        let count = effectiveColumns(containerWidth)
        let width = max(1, (containerWidth - 32 - CGFloat(count - 1) * 12) / CGFloat(count) - 16)
        return ScrollView {
            LazyVStack(spacing: 12) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 12), count: count), spacing: 12) {
                    ForEach(snapshot.playlists) { playlist in
                        NavigationLink {
                            destination(playlist)
                        } label: {
                            UserPlaylistGridCard(playlist: playlist, resizeWidth: width)
                        }
                        .buttonStyle(.plain)
                        .onAppear {
                            if playlist.id == snapshot.playlists.last?.id {
                                viewModel.loadMoreIfNeeded(currentItemID: playlist.id)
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

    private func destination(_ playlist: UserPlaylistRow) -> some View {
        UserVideoListView(
            title: playlist.title,
            emptyMessage: String(localized: "暂无清单视频"),
            feature: environment.playlistVideoListFeature(listCode: playlist.listCode),
            environment: environment,
            persistenceKey: playlist.listCode
        )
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
                    Text("设置自动保存，仅影响播放清单目录；每个清单内部的显示设置独立保存。")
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

    private func footer(snapshot: UserPlaylistScreenSnapshot) -> some View {
        PaginationFooterView(
            isLoadingMore: {
                if case .loadingMore = viewModel.state { return true }
                return false
            }(),
            hasNext: snapshot.hasNext,
            loadMoreError: snapshot.loadMoreError,
            isEmpty: snapshot.playlists.isEmpty,
            onRetry: { viewModel.loadMoreIfNeeded(currentItemID: snapshot.playlists.last?.id) }
        )
    }
}

private struct UserPlaylistRowView: View {
    let playlist: UserPlaylistRow
    let coverWidth: CGFloat

    var body: some View {
        HStack(spacing: 12) {
            CachedRemoteImage(urlString: playlist.coverUrl, resizeWidth: coverWidth)
                .frame(width: coverWidth, height: coverWidth * 9 / 16)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 4) {
                Text(playlist.title).lineLimit(2)
                Text(String(format: String(localized: "playlist.video_count"), playlist.total))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .measureListCoverRowWidth()
        .padding(.vertical, 4)
    }
}

private struct UserPlaylistGridCard: View {
    let playlist: UserPlaylistRow
    let resizeWidth: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            VideoCardCover(urlString: playlist.coverUrl, resizeWidth: resizeWidth, layout: .landscape)
            Text(playlist.title)
                .font(.subheadline.weight(.semibold)).lineLimit(2)
                .frame(maxWidth: .infinity, minHeight: 38, alignment: .topLeading)
            Text(String(format: String(localized: "playlist.video_count"), playlist.total))
                .font(.caption).foregroundStyle(.secondary)
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .videoCardSurface()
    }
}
