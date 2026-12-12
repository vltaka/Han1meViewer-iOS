import SwiftUI
import Combine

// Test doubles for the app services used by the real PaginatedViewModel.
private enum VerificationError: Error { case required }
enum DomainErrorCode {
    static func isCloudflare(_ error: Error) -> Bool { error is VerificationError }
}
enum ErrorMessage {
    static func userFriendly(_ error: Error) -> String { "Verification required" }
}
enum AppLogger { static func log(_ message: String) {} }
enum AppDomain {
    static let currentHomeURL = "https://example.org/"
}
@MainActor enum CloudflareChallengeCenter {
    enum Outcome { case cancelled, resolved }
    static var outcome = Outcome.cancelled
    static var requests = 0
    static var requestedURLs: [URL] = []

    static func requestChallenge(url: URL) {
        requests += 1
        requestedURLs.append(url)
        switch outcome {
        case .cancelled:
            CloudflareRetryCenter.signalFailed(reason: "Verification cancelled")
        case .resolved:
            CloudflareRetryCenter.signalResolved()
        }
    }
}

private struct Snapshot: PaginatedSnapshot {
    let page: Int32
    var hasNext = true
    var loadMoreError: String?
    var lastItemID: String? { "last" }
    var loadMoreTriggerIDs = ["last"]
    func withLoadMoreError(_ message: String) -> Self {
        var updated = self
        updated.loadMoreError = message
        return updated
    }
}

// No prefetch override: other screens must retain their last-row-only behavior.
private struct LastRowSnapshot: PaginatedSnapshot {
    let page: Int32 = 1
    let hasNext = true
    let loadMoreError: String? = nil
    let lastItemID: String?
    func withLoadMoreError(_ message: String) -> Self { self }
}

@MainActor private final class Model: PaginatedViewModel<Snapshot> {
    var calls = 0
    var succeedsImmediately = false
    var succeedsAfterChallenge = false
    override func executeLoad(page: Int32, appendingTo snapshot: Snapshot?, generation: Int) async {
        calls += 1
        guard generation == currentGeneration else { return }
        if succeedsImmediately || (succeedsAfterChallenge && calls > 1) {
            applyLoadResult(Snapshot(page: page))
        } else {
            applyLoadError(VerificationError.required, appendingTo: snapshot, requestedPage: page)
        }
    }
}

@main private struct PaginationRegressionTests {
    @MainActor static func observe(
        _ model: Model,
        matching predicate: @escaping (Model.State) -> Bool,
        action: () -> Void
    ) async -> Model.State {
        var observation: AnyCancellable?
        let state: Model.State = await withCheckedContinuation { continuation in
            observation = model.$state.filter(predicate).first().sink { state in
                continuation.resume(returning: state)
            }
            action()
        }
        observation?.cancel()
        return state
    }

    @MainActor static func main() async {
        precondition(LastRowSnapshot(lastItemID: "last").loadMoreTriggerIDs == ["last"])
        precondition(LastRowSnapshot(lastItemID: nil).loadMoreTriggerIDs.isEmpty)
        print("PASS: screens without prefetch overrides retain last-row-only behavior")

        let prefetch = Model()
        prefetch.succeedsImmediately = true
        prefetch.applyLoadResult(Snapshot(page: 3, loadMoreTriggerIDs: ["near", "last"]))
        prefetch.loadMoreIfNeeded(currentItemID: nil)
        prefetch.loadMoreIfNeeded(currentItemID: "first")
        precondition(!prefetch.state.isLoading && prefetch.calls == 0)
        _ = await observe(prefetch, matching: {
            if case .loaded(let snapshot) = $0 { return snapshot.page == 4 }
            return false
        }, action: {
            prefetch.loadMoreIfNeeded(currentItemID: "near")
            precondition(prefetch.state.isLoading, "A near-end row must start the next page immediately")
            // Several visible rows can appear in the same turn; only one may
            // enqueue work before the asynchronous request starts running.
            prefetch.loadMoreIfNeeded(currentItemID: "last")
            prefetch.loadMoreIfNeeded(currentItemID: "near")
        })
        precondition(prefetch.calls == 1)
        print("PASS: near-end rows prefetch one next page without duplicate requests")

        let finished = Model()
        finished.applyLoadResult(Snapshot(page: 3, hasNext: false, loadMoreTriggerIDs: ["near", "last"]))
        finished.loadMoreIfNeeded(currentItemID: "near")
        finished.loadMoreIfNeeded(currentItemID: "last")
        precondition(!finished.state.isLoading && finished.calls == 0)
        let empty = Model()
        empty.applyLoadResult(Snapshot(page: 1, loadMoreTriggerIDs: []))
        empty.loadMoreIfNeeded(currentItemID: nil)
        empty.loadMoreIfNeeded(currentItemID: "last")
        precondition(!empty.state.isLoading && empty.calls == 0)
        print("PASS: exhausted pages and empty trigger windows never prefetch")

        CloudflareChallengeCenter.outcome = .cancelled
        CloudflareChallengeCenter.requests = 0
        let initial = Model()
        let initialState = await observe(initial, matching: {
            if case .failed = $0 { return true }
            return false
        }, action: { initial.load() })
        precondition(!initialState.isLoading)
        precondition(CloudflareChallengeCenter.requests == 1)
        print("PASS: cancelling first-page verification leaves a retryable error")

        let paged = Model()
        paged.applyLoadResult(Snapshot(page: 3, loadMoreTriggerIDs: ["near", "last"]))
        let cancelledPage = await observe(paged, matching: {
            if case .loaded(let snapshot) = $0 { return snapshot.loadMoreError != nil }
            return false
        }, action: { paged.loadMoreIfNeeded(currentItemID: "near") })
        guard case .loaded(let preserved) = cancelledPage else { fatalError("Missing existing results") }
        precondition(preserved.page == 3 && preserved.hasNext)
        precondition(preserved.loadMoreTriggerIDs == ["near", "last"])
        paged.succeedsImmediately = true
        let retriedPage = await observe(paged, matching: {
            if case .loaded(let snapshot) = $0 { return snapshot.page == 4 }
            return false
        }, action: { paged.loadMoreIfNeeded(currentItemID: "last") })
        precondition(!retriedPage.isLoading)
        print("PASS: cancelling pagination preserves results and permits retrying the same next page")

        CloudflareChallengeCenter.outcome = .resolved
        CloudflareChallengeCenter.requests = 0
        let resolved = Model()
        resolved.succeedsAfterChallenge = true
        _ = await observe(resolved, matching: {
            if case .loaded = $0 { return true }
            return false
        }, action: { resolved.load() })
        precondition(resolved.calls == 2)
        precondition(CloudflareChallengeCenter.requests == 1)
        precondition(CloudflareChallengeCenter.requestedURLs.allSatisfy {
            $0.absoluteString == AppDomain.currentHomeURL
        })
        precondition(!CloudflareRetryCenter.hasPendingReads)
        print("PASS: successful verification uses the current site and retries exactly once")

        CloudflareChallengeCenter.requests = 0
        let resolvedPage = Model()
        resolvedPage.succeedsAfterChallenge = true
        resolvedPage.applyLoadResult(Snapshot(page: 3))
        _ = await observe(resolvedPage, matching: {
            if case .loaded(let snapshot) = $0 { return snapshot.page == 4 }
            return false
        }, action: { resolvedPage.loadMoreIfNeeded(currentItemID: "last") })
        precondition(resolvedPage.calls == 2)
        precondition(CloudflareChallengeCenter.requests == 1)
        precondition(!CloudflareRetryCenter.hasPendingReads)
        print("PASS: successful pagination verification retries the requested next page")

        CloudflareChallengeCenter.requests = 0
        let stillBlocked = Model()
        _ = await observe(stillBlocked, matching: {
            if case .failed = $0 { return true }
            return false
        }, action: { stillBlocked.load() })
        precondition(stillBlocked.calls == 2)
        precondition(CloudflareChallengeCenter.requests == 1)
        precondition(!CloudflareRetryCenter.hasPendingReads)
        print("PASS: a second challenge response fails without reopening verification")
    }
}
