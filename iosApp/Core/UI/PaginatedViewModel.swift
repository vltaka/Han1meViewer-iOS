import SwiftUI

protocol PaginatedSnapshot {
    var page: Int32 { get }
    var hasNext: Bool { get }
    var loadMoreError: String? { get }
    var lastItemID: String? { get }
    var loadMoreTriggerIDs: [String] { get }
    func withLoadMoreError(_ message: String) -> Self
}

extension PaginatedSnapshot {
    // Screens opt into prefetching; existing screens still wait for the last row.
    var loadMoreTriggerIDs: [String] { lastItemID.map { [$0] } ?? [] }
}

@MainActor
class PaginatedViewModel<S: PaginatedSnapshot>: ObservableObject {
    enum State {
        case idle
        case loading
        case loaded(S)
        case loadingMore(S)
        case failed(String)
    }

    @Published var state: State = .idle

    private var currentPage: Int32 = 0
    private var hasNextPage = false
    private var loadTask: Task<Void, Never>?
    private var loadMoreTask: Task<Void, Never>?
    private var requestGeneration = 0
    private var isRetryingCF = false
    private var cloudflareRetryTask: Task<Void, Never>?

    deinit {
        loadTask?.cancel()
        loadMoreTask?.cancel()
        cloudflareRetryTask?.cancel()
        isRetryingCF = false
    }

    func load() {
        loadTask?.cancel()
        loadMoreTask?.cancel()
        cloudflareRetryTask?.cancel()
        isRetryingCF = false
        requestGeneration += 1
        let generation = requestGeneration
        currentPage = 0
        hasNextPage = false
        state = .loading
        loadTask = Task { [weak self] in
            await self?.executeLoad(page: 1, appendingTo: nil, generation: generation)
        }
    }

    func refresh() async {
        loadTask?.cancel()
        loadMoreTask?.cancel()
        cloudflareRetryTask?.cancel()
        isRetryingCF = false
        requestGeneration += 1
        let generation = requestGeneration
        currentPage = 0
        hasNextPage = false
        let existingSnapshot: S? = switch state {
        case .loaded(let snapshot), .loadingMore(let snapshot): snapshot
        case .idle, .loading, .failed: nil
        }
        await executeLoad(page: 1, appendingTo: existingSnapshot, generation: generation)
    }

    func loadIfNeeded() {
        if case .idle = state {
            load()
        }
    }

    func loadMoreIfNeeded(currentItemID: String?) {
        guard hasNextPage, !state.isLoading else { return }
        guard case .loaded(let snapshot) = state else { return }
        guard let currentItemID, snapshot.loadMoreTriggerIDs.contains(currentItemID) else { return }

        let nextPage = currentPage + 1
        let generation = requestGeneration
        state = .loadingMore(snapshot)
        loadMoreTask = Task { [weak self] in
            await self?.executeLoad(page: nextPage, appendingTo: snapshot, generation: generation)
        }
    }

    func cancelLoading() {
        requestGeneration += 1
        loadTask?.cancel()
        loadMoreTask?.cancel()
        cloudflareRetryTask?.cancel()
        isRetryingCF = false
        switch state {
        case .loading:
            state = .idle
        case .loadingMore(let snapshot):
            state = .loaded(snapshot)
        case .idle, .loaded, .failed:
            break
        }
    }

    func resetPaginationToIdle() {
        loadTask?.cancel()
        loadMoreTask?.cancel()
        cloudflareRetryTask?.cancel()
        isRetryingCF = false
        requestGeneration += 1
        currentPage = 0
        hasNextPage = false
        state = .idle
    }

    var currentGeneration: Int { requestGeneration }

    func applyLoadResult(_ snapshot: S) {
        currentPage = snapshot.page
        hasNextPage = snapshot.hasNext
        state = .loaded(snapshot)
    }

    func applyLoadError(_ error: Error, appendingTo existingSnapshot: S?, requestedPage: Int32? = nil) {
        if DomainErrorCode.isCloudflare(error) && !isRetryingCF {
            // Register a cancellable waiter before presenting the challenge.
            let page = requestedPage ?? existingSnapshot?.page ?? 1
            let generation = requestGeneration
            cloudflareRetryTask?.cancel()
            cloudflareRetryTask = Task { [weak self] in
                await self?.retryAfterCloudflare(page: page, appendingTo: existingSnapshot, generation: generation, error: error)
            }
            return
        }

        if let existingSnapshot {
            // Refresh resets pagination before requesting page one. Restore
            // the visible snapshot's metadata on failure so retry still works.
            currentPage = existingSnapshot.page
            hasNextPage = existingSnapshot.hasNext
            state = .loaded(existingSnapshot.withLoadMoreError(ErrorMessage.userFriendly(error)))
        } else {
            state = .failed(ErrorMessage.userFriendly(error))
        }
        AppLogger.log("load failed: \(ErrorMessage.userFriendly(error))")
    }

    func setFailed(_ message: String) {
        state = .failed(message)
    }

    /// Subclasses override this to perform the actual data loading.
    /// Call `applyLoadResult` on success or `applyLoadError` on failure.
    func executeLoad(page: Int32, appendingTo existingSnapshot: S?, generation: Int) async {
        fatalError("Subclasses must override executeLoad")
    }

    /// Retries after Cloudflare challenge is resolved.
    private func retryAfterCloudflare(page: Int32, appendingTo existingSnapshot: S?, generation: Int, error: Error) async {
        guard !isRetryingCF, generation == requestGeneration else { return }
        isRetryingCF = true
        defer {
            if generation == requestGeneration { isRetryingCF = false }
        }
        do {
            guard let url = URL(string: AppDomain.currentHomeURL) else {
                applyLoadError(error, appendingTo: existingSnapshot, requestedPage: page)
                return
            }
            try await CloudflareRetryCenter.waitForResolution(url: url)
            guard generation == requestGeneration, !Task.isCancelled else { return }
            await executeLoad(page: page, appendingTo: existingSnapshot, generation: generation)
        } catch {
            guard generation == requestGeneration, !Task.isCancelled else { return }
            // A failed/cancelled browser challenge leaves a retryable page.
            applyLoadError(error, appendingTo: existingSnapshot, requestedPage: page)
        }
    }
}

extension PaginatedViewModel.State {
    var isLoading: Bool {
        switch self {
        case .loading, .loadingMore:
            return true
        case .idle, .loaded, .failed:
            return false
        }
    }
}
