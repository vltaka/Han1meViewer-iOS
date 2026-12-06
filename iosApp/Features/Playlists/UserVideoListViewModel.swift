import Foundation
import Han1meShared

@MainActor
final class UserVideoListViewModel: PaginatedViewModel<UserVideoListScreenSnapshot> {
    @Published var actionErrorMessage: String?

    private let loadPage: (Int32) async throws -> UserVideoListSnapshot
    private let removeVideo: ((String) async throws -> UserVideoListMutationSnapshot)?
    private let postsFavoriteChange: Bool
    private var appliedFavoriteRevision = VideoLibraryChangeNotification.favoritesRevision
    private var requestedFavoriteRevision = 0
    private var requestedRevisionGeneration = 0
    private var isApplyingFavoriteRevision = false
    private var mutationTask: Task<Void, Never>?
    private var mutationGeneration = 0

    init(feature: UserVideoListFeature, postsFavoriteChange: Bool = false) {
        self.postsFavoriteChange = postsFavoriteChange
        self.loadPage = { page in
            try await feature.load(page: page)
        }
        self.removeVideo = { videoCode in
            try await feature.remove(videoCode: videoCode)
        }
    }

    init(feature: PlaylistVideoListFeature) {
        self.postsFavoriteChange = false
        self.loadPage = { page in
            try await feature.load(page: page)
        }
        self.removeVideo = nil
    }

    var canRemoveItems: Bool {
        removeVideo != nil
    }

    override func load() {
        requestedFavoriteRevision = VideoLibraryChangeNotification.favoritesRevision
        requestedRevisionGeneration = currentGeneration + 1
        isApplyingFavoriteRevision = true
        super.load()
    }

    override func refresh() async {
        requestedFavoriteRevision = VideoLibraryChangeNotification.favoritesRevision
        requestedRevisionGeneration = currentGeneration + 1
        isApplyingFavoriteRevision = true
        await super.refresh()
    }

    func refreshIfFavoriteListChanged() async {
        guard postsFavoriteChange,
              VideoLibraryChangeNotification.favoritesRevision != appliedFavoriteRevision else { return }
        let revision = VideoLibraryChangeNotification.favoritesRevision
        if isApplyingFavoriteRevision, requestedFavoriteRevision == revision,
           requestedRevisionGeneration == currentGeneration { return }
        if case .idle = state {
            load()
        } else {
            await refresh()
        }
    }

    override func loadIfNeeded() {
        let revision = VideoLibraryChangeNotification.favoritesRevision
        if postsFavoriteChange, revision != appliedFavoriteRevision {
            if case .idle = state {
                load()
            } else {
                Task { await refreshIfFavoriteListChanged() }
            }
            return
        }
        super.loadIfNeeded()
    }

    private func markFavoriteRevisionApplied(for generation: Int, page: Int32) {
        guard postsFavoriteChange, page == 1, generation == requestedRevisionGeneration,
              case .loaded(let snapshot) = state, snapshot.loadMoreError == nil else { return }
        appliedFavoriteRevision = max(appliedFavoriteRevision, requestedFavoriteRevision)
    }

    func delete(at offsets: IndexSet) {
        guard let removeVideo else { return }
        guard case .loaded(let snapshot) = state else { return }

        cancelLoading()
        isApplyingFavoriteRevision = false
        let videoCodes = offsets.map { snapshot.videos[$0].videoCode }
        state = .loaded(snapshot.removing(videoCodes: videoCodes))
        actionErrorMessage = nil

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
                            let result = try await removeVideo(videoCode)
                            if result.authRequired {
                                throw NSError(
                                    domain: "UserVideoListMutation", code: 401,
                                    userInfo: [NSLocalizedDescriptionKey: String(localized: "user_list.auth.required")]
                                )
                            }
                        }
                    }
                    try await group.waitForAll()
                }
                if postsFavoriteChange {
                    VideoLibraryChangeNotification.postFavoritesChange(source: self)
                }
                guard generation == mutationGeneration else { return }
                await refresh()
            } catch {
                if postsFavoriteChange {
                    VideoLibraryChangeNotification.postFavoritesChange(source: self)
                }
                guard generation == mutationGeneration else { return }
                CloudflareChallengeCenter.requestChallengeIfNeeded(for: error)
                actionErrorMessage = ErrorMessage.userFriendly(error)
                await refresh()
            }
        }
    }

    override func executeLoad(page: Int32, appendingTo existingSnapshot: UserVideoListScreenSnapshot?, generation: Int) async {
        do {
            defer {
                if page == 1 && generation == requestedRevisionGeneration {
                    isApplyingFavoriteRevision = false
                }
            }
            let snapshot = try await loadPage(page)
            guard !Task.isCancelled, generation == currentGeneration else { return }
            if snapshot.authRequired {
                setFailed(String(localized: "user_list.auth.required"))
                return
            }
            let screenSnapshot = UserVideoListScreenSnapshot(snapshot, appendingTo: page == 1 ? nil : existingSnapshot)
            applyLoadResult(screenSnapshot)
            markFavoriteRevisionApplied(for: generation, page: page)
        } catch is CancellationError {
            return
        } catch {
            guard !Task.isCancelled, generation == currentGeneration else { return }
            applyLoadError(error, appendingTo: existingSnapshot, requestedPage: page)
        }
    }
}

struct UserVideoListScreenSnapshot: PaginatedSnapshot {
    let page: Int32
    let hasNext: Bool
    let listDescription: String?
    let videos: [UserVideoListRow]
    let loadMoreError: String?

    var lastItemID: String? { videos.last?.id }
    var loadMoreTriggerIDs: [String] { videos.suffix(6).map(\.id) }

    init(_ snapshot: UserVideoListSnapshot, appendingTo existingSnapshot: UserVideoListScreenSnapshot? = nil) {
        page = snapshot.page
        hasNext = snapshot.hasNext
        listDescription = snapshot.listDescription ?? existingSnapshot?.listDescription

        let videoCount = Int(snapshot.videoCount())
        let newVideos: [UserVideoListRow] = (0..<videoCount).compactMap { index in
            guard let video = snapshot.videoAt(index: Int32(index)) else {
                return nil
            }
            return UserVideoListRow(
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
        listDescription: String?,
        videos: [UserVideoListRow],
        loadMoreError: String?
    ) {
        self.page = page
        self.hasNext = hasNext
        self.listDescription = listDescription
        self.videos = videos
        self.loadMoreError = loadMoreError
    }

    func withLoadMoreError(_ message: String) -> UserVideoListScreenSnapshot {
        UserVideoListScreenSnapshot(
            page: page,
            hasNext: hasNext,
            listDescription: listDescription,
            videos: videos,
            loadMoreError: message
        )
    }

    func removing(videoCodes: [String]) -> UserVideoListScreenSnapshot {
        let removed = Set(videoCodes)
        return UserVideoListScreenSnapshot(
            page: page,
            hasNext: hasNext,
            listDescription: listDescription,
            videos: videos.filter { !removed.contains($0.videoCode) },
            loadMoreError: loadMoreError
        )
    }
}

struct UserVideoListRow: Identifiable {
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
