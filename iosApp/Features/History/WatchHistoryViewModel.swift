import Foundation
import Han1meShared

@MainActor
final class WatchHistoryViewModel: ObservableObject {
    enum State {
        case idle
        case loading
        case loaded(WatchHistoryScreenSnapshot)
        case failed(String)
    }

    @Published private(set) var state: State = .idle

    private let watchHistoryFeature: WatchHistoryFeature
    private var loadTask: Task<Void, Never>?
    private var requestGeneration = 0
    private var appliedHistoryRevision = VideoLibraryChangeNotification.localWatchHistoryRevision
    private var requestedHistoryRevision = 0
    private var requestedRevisionGeneration = 0
    private var isApplyingHistoryRevision = false

    init(watchHistoryFeature: WatchHistoryFeature) {
        self.watchHistoryFeature = watchHistoryFeature
    }

    deinit {
        loadTask?.cancel()
    }

    func loadIfNeeded() {
        let revision = VideoLibraryChangeNotification.localWatchHistoryRevision
        if revision != appliedHistoryRevision {
            if case .idle = state {
                load()
            } else {
                Task { await refreshIfHistoryChanged() }
            }
            return
        }
        guard case .idle = state else { return }
        load()
    }

    func refreshIfHistoryChanged() async {
        let revision = VideoLibraryChangeNotification.localWatchHistoryRevision
        guard revision != appliedHistoryRevision else { return }
        if isApplyingHistoryRevision, requestedHistoryRevision == revision,
           requestedRevisionGeneration == requestGeneration { return }
        if case .idle = state {
            load()
        } else {
            await refresh()
        }
    }

    func load() {
        loadTask?.cancel()
        requestGeneration += 1
        let generation = requestGeneration
        requestedHistoryRevision = VideoLibraryChangeNotification.localWatchHistoryRevision
        requestedRevisionGeneration = generation
        isApplyingHistoryRevision = true
        state = .loading
        let feature = watchHistoryFeature
        loadTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if generation == requestedRevisionGeneration {
                    isApplyingHistoryRevision = false
                }
            }
            let snapshot = await Task.detached {
                feature.loadRecent()
            }.value
            guard !Task.isCancelled, generation == requestGeneration else { return }
            state = .loaded(WatchHistoryScreenSnapshot(snapshot))
            markHistoryRevisionApplied(for: generation)
        }
    }

    func refresh() async {
        loadTask?.cancel()
        requestGeneration += 1
        let generation = requestGeneration
        requestedHistoryRevision = VideoLibraryChangeNotification.localWatchHistoryRevision
        requestedRevisionGeneration = generation
        isApplyingHistoryRevision = true
        let feature = watchHistoryFeature
        defer {
            if generation == requestedRevisionGeneration {
                isApplyingHistoryRevision = false
            }
        }
        let snapshot = await Task.detached {
            feature.loadRecent()
        }.value
        guard !Task.isCancelled, generation == requestGeneration else { return }
        state = .loaded(WatchHistoryScreenSnapshot(snapshot))
        markHistoryRevisionApplied(for: generation)
    }

    private func markHistoryRevisionApplied(for generation: Int) {
        guard generation == requestedRevisionGeneration else { return }
        appliedHistoryRevision = max(appliedHistoryRevision, requestedHistoryRevision)
    }

    func delete(videoCode: String) {
        loadTask?.cancel()
        requestGeneration += 1
        let generation = requestGeneration
        let revisionAtStart = VideoLibraryChangeNotification.localWatchHistoryRevision
        let feature = watchHistoryFeature
        loadTask = Task { [weak self] in
            guard let self else { return }
            let snapshot = await Task.detached {
                feature.delete(videoCode: videoCode)
            }.value
            let revisionBeforePost = VideoLibraryChangeNotification.localWatchHistoryRevision
            VideoLibraryChangeNotification.postLocalWatchHistoryChange(source: self)
            guard !Task.isCancelled, generation == requestGeneration else {
                Task { await self.refreshIfHistoryChanged() }
                return
            }
            state = .loaded(WatchHistoryScreenSnapshot(snapshot))
            if revisionBeforePost == revisionAtStart {
                appliedHistoryRevision = VideoLibraryChangeNotification.localWatchHistoryRevision
            } else {
                appliedHistoryRevision = max(appliedHistoryRevision, revisionAtStart)
                Task { await self.refreshIfHistoryChanged() }
            }
        }
    }
}

struct WatchHistoryScreenSnapshot {
    let items: [WatchHistoryRow]

    init(_ snapshot: WatchHistorySnapshot) {
        let count = Int(snapshot.itemCount())
        items = (0..<count).compactMap { index in
            guard let item = snapshot.itemAt(index: Int32(index)) else {
                return nil
            }
            return WatchHistoryRow(
                videoCode: item.videoCode,
                title: item.title,
                coverUrl: item.coverUrl,
                watchedAtEpochMillis: item.watchedAtEpochMillis,
                playbackPositionMillis: item.playbackPositionMillis
            )
        }
    }
}

struct WatchHistoryRow: Identifiable {
    let videoCode: String
    let title: String
    let coverUrl: String?
    let watchedAtEpochMillis: Int64
    let playbackPositionMillis: Int64

    var id: String { videoCode }

    var watchedAtText: String {
        let date = Date(timeIntervalSince1970: TimeInterval(watchedAtEpochMillis) / 1000)
        return WatchHistoryRow.dateFormatter.string(from: date)
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter
    }()
}
