import Foundation
import Han1meShared

@MainActor
final class OnlineWatchHistoryViewModel: PaginatedViewModel<OnlineWatchHistoryScreenSnapshot> {
    enum SortMode: String, CaseIterable, Identifiable {
        case latest
        case popular
        case oldest

        var id: String { rawValue }

        var title: String {
            switch self {
            case .latest:
                return String(localized: "online_history.sort.latest")
            case .popular:
                return String(localized: "online_history.sort.popular")
            case .oldest:
                return String(localized: "online_history.sort.oldest")
            }
        }
    }

    @Published var sortMode: SortMode = .latest
    @Published var actionErrorMessage: String?

    private let feature: OnlineWatchHistoryFeature
    private var mutationTask: Task<Void, Never>?
    private var deletedVideoCodes = Set<String>()
    private var appliedHistoryRevision = VideoLibraryChangeNotification.onlineWatchHistoryRevision
    private var requestedHistoryRevision = 0
    private var requestedRevisionGeneration = 0
    private var isApplyingHistoryRevision = false
    private var mutationGeneration = 0

    init(feature: OnlineWatchHistoryFeature) {
        self.feature = feature
    }

    override func load() {
        requestedHistoryRevision = VideoLibraryChangeNotification.onlineWatchHistoryRevision
        requestedRevisionGeneration = currentGeneration + 1
        isApplyingHistoryRevision = true
        super.load()
    }

    override func refresh() async {
        requestedHistoryRevision = VideoLibraryChangeNotification.onlineWatchHistoryRevision
        requestedRevisionGeneration = currentGeneration + 1
        isApplyingHistoryRevision = true
        await super.refresh()
    }

    override func loadIfNeeded() {
        let revision = VideoLibraryChangeNotification.onlineWatchHistoryRevision
        if revision != appliedHistoryRevision {
            if case .idle = state {
                load()
            } else {
                Task { await refreshIfHistoryChanged() }
            }
            return
        }
        super.loadIfNeeded()
    }

    func refreshIfHistoryChanged() async {
        let revision = VideoLibraryChangeNotification.onlineWatchHistoryRevision
        guard revision != appliedHistoryRevision else { return }
        if isApplyingHistoryRevision,
           requestedHistoryRevision == revision,
           requestedRevisionGeneration == currentGeneration { return }
        if case .idle = state {
            load()
        } else {
            await refresh()
        }
    }

    private func markHistoryRevisionApplied(for generation: Int, page: Int32) {
        guard page == 1, generation == requestedRevisionGeneration,
              case .loaded(let snapshot) = state, snapshot.loadMoreError == nil else { return }
        appliedHistoryRevision = max(appliedHistoryRevision, requestedHistoryRevision)
    }

    func changeSortMode(_ mode: SortMode) {
        guard sortMode != mode else { return }
        sortMode = mode
        load()
    }

    func delete(at offsets: IndexSet) {
        let snapshot: OnlineWatchHistoryScreenSnapshot
        let wasLoadingMore: Bool
        switch state {
        case .loaded(let current):
            snapshot = current
            wasLoadingMore = false
        case .loadingMore(let current):
            snapshot = current
            wasLoadingMore = true
        case .idle, .loading, .failed:
            return
        }

        let videoCodes = offsets.compactMap { index in
            snapshot.videos.indices.contains(index) ? snapshot.videos[index].videoCode : nil
        }
        guard !videoCodes.isEmpty else { return }

        deletedVideoCodes.formUnion(videoCodes)
        isApplyingHistoryRevision = false
        let updated = snapshot.removing(videoCodes: videoCodes)
        state = wasLoadingMore ? .loadingMore(updated) : .loaded(updated)
        actionErrorMessage = nil

        let feature = feature
        let csrfToken = snapshot.csrfToken
        mutationGeneration &+= 1
        let generation = mutationGeneration
        let previousMutation = mutationTask
        mutationTask = Task { [weak self] in
            guard let self else { return }
            await previousMutation?.value
            guard !Task.isCancelled else { return }
            do {
                try await withThrowingTaskGroup(of: Void.self) { group in
                    for videoCode in videoCodes {
                        group.addTask {
                            _ = try await feature.remove(videoCode: videoCode, csrfToken: csrfToken)
                        }
                    }
                    try await group.waitForAll()
                }
                VideoLibraryChangeNotification.postOnlineWatchHistoryChange(source: self)
                guard generation == mutationGeneration else { return }
                await refresh()
                guard generation == mutationGeneration else { return }
                deletedVideoCodes.removeAll()
            } catch {
                VideoLibraryChangeNotification.postOnlineWatchHistoryChange(source: self)
                guard generation == mutationGeneration else { return }
                deletedVideoCodes.removeAll()
                CloudflareChallengeCenter.requestChallengeIfNeeded(for: error)
                actionErrorMessage = ErrorMessage.userFriendly(error)
                await refresh()
                guard generation == mutationGeneration else { return }
            }
        }
    }

    override func executeLoad(page: Int32, appendingTo existingSnapshot: OnlineWatchHistoryScreenSnapshot?, generation: Int) async {
        do {
            defer {
                if page == 1 && generation == requestedRevisionGeneration {
                    isApplyingHistoryRevision = false
                }
            }
            let snapshot: OnlineWatchHistorySnapshot
            switch sortMode {
            case .latest:
                snapshot = try await feature.loadLatest(page: page)
            case .popular:
                snapshot = try await feature.loadPopular(page: page)
            case .oldest:
                snapshot = try await feature.loadOldest(page: page)
            }

            guard !Task.isCancelled, generation == currentGeneration else { return }
            if snapshot.authRequired {
                setFailed(String(localized: "online_history.auth.required"))
                return
            }

            let latestExisting: OnlineWatchHistoryScreenSnapshot? = {
                guard page != 1 else { return nil }
                if case .loadingMore(let current) = state { return current }
                return existingSnapshot
            }()
            var screenSnapshot = OnlineWatchHistoryScreenSnapshot(snapshot, appendingTo: latestExisting)
            if !deletedVideoCodes.isEmpty {
                screenSnapshot = screenSnapshot.removing(videoCodes: Array(deletedVideoCodes))
            }
            applyLoadResult(screenSnapshot)
            markHistoryRevisionApplied(for: generation, page: page)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, generation == currentGeneration else { return }
            let latestExisting: OnlineWatchHistoryScreenSnapshot? = {
                if case .loadingMore(let current) = state { return current }
                return existingSnapshot
            }()
            let visibleSnapshot = latestExisting.map { $0.removing(videoCodes: Array(deletedVideoCodes)) }
            applyLoadError(error, appendingTo: visibleSnapshot, requestedPage: page)
        }
    }
}

struct OnlineWatchHistoryScreenSnapshot: PaginatedSnapshot {
    let page: Int32
    let hasNext: Bool
    let csrfToken: String?
    let videos: [OnlineWatchHistoryRow]
    let loadMoreError: String?

    var lastItemID: String? { videos.last?.id }
    var loadMoreTriggerIDs: [String] { videos.suffix(6).map(\.id) }

    init(_ snapshot: OnlineWatchHistorySnapshot, appendingTo existingSnapshot: OnlineWatchHistoryScreenSnapshot? = nil) {
        page = snapshot.page
        hasNext = snapshot.hasNext
        csrfToken = snapshot.csrfToken ?? existingSnapshot?.csrfToken

        let videoCount = Int(snapshot.videoCount())
        let newVideos: [OnlineWatchHistoryRow] = (0..<videoCount).compactMap { index in
            guard let video = snapshot.videoAt(index: Int32(index)) else {
                return nil
            }
            return OnlineWatchHistoryRow(
                videoCode: video.videoCode,
                title: video.title,
                coverUrl: video.coverUrl,
                duration: video.duration,
                views: video.views,
                artist: video.artist,
                uploadTime: video.uploadTime
            )
        }

        videos = mergeByIdentifiable(existingSnapshot?.videos ?? [], with: newVideos)
        loadMoreError = nil
    }

    private init(
        page: Int32,
        hasNext: Bool,
        csrfToken: String?,
        videos: [OnlineWatchHistoryRow],
        loadMoreError: String?
    ) {
        self.page = page
        self.hasNext = hasNext
        self.csrfToken = csrfToken
        self.videos = videos
        self.loadMoreError = loadMoreError
    }

    func withLoadMoreError(_ message: String) -> OnlineWatchHistoryScreenSnapshot {
        OnlineWatchHistoryScreenSnapshot(
            page: page,
            hasNext: hasNext,
            csrfToken: csrfToken,
            videos: videos,
            loadMoreError: message
        )
    }

    func removing(videoCodes: [String]) -> OnlineWatchHistoryScreenSnapshot {
        OnlineWatchHistoryScreenSnapshot(
            page: page,
            hasNext: hasNext,
            csrfToken: csrfToken,
            videos: videos.filter { !videoCodes.contains($0.videoCode) },
            loadMoreError: loadMoreError
        )
    }
}

struct OnlineWatchHistoryRow: Identifiable {
    let videoCode: String
    let title: String
    let coverUrl: String?
    let duration: String?
    let views: String?
    let artist: String?
    let uploadTime: String?

    var id: String { videoCode }

    var metadata: String {
        [artist, uploadTime, duration, views]
            .compactMap { value in
                guard let value, !value.isEmpty else { return nil }
                return value
            }
            .joined(separator: " · ")
    }
}
