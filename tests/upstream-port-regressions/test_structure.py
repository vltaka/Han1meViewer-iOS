"""Static guards for selectively ported upstream stability fixes.

Run: python3 -m unittest discover -s tests/upstream-port-regressions -v
These validate source contracts only; they do not compile Swift or exercise UIKit.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
IOS = ROOT / "iosApp"


def source(path: str) -> str:
    return (IOS / path).read_text()


def source_shared(path: str) -> str:
    return (ROOT / "shared/src/commonMain/kotlin/com/yenaly/han1meviewer/shared" / path).read_text()


class UpstreamPortRegressionTests(unittest.TestCase):
    def test_search_options_use_search_key_identity(self):
        options = source("Features/Search/SearchFilterOptions.swift")
        self.assertIn("static func == (lhs: SearchFilterOption, rhs: SearchFilterOption)", options)
        self.assertIn("return lhsKey == rhsKey", options)
        self.assertIn("hasher.combine(searchKey ?? id)", options)
        self.assertIn("func resolveGenre(_ key: String)", options)
        self.assertIn("func resolveTag(_ key: String)", options)

    def test_search_history_restores_catalog_labels_and_clears_absent_filters(self):
        model = source("Features/Search/SearchViewModel.swift")
        view = source("Features/Search/SearchView.swift")
        self.assertIn("restored.toFilterState(catalog: catalog)", model)
        self.assertIn("filters.reset()", model[model.index("func restoreFromHistory"):model.index("func search(")])
        self.assertIn("catalog.resolveGenre(genre)", model)
        self.assertIn("catalog.resolveTag($0)", model)
        self.assertIn("catalog.resolveBrand($0)", model)
        self.assertIn("await loadCatalogIfNeeded()", view)
        self.assertIn("restoreFromHistory(item, catalog: catalog)", view)

    def test_retry_preserves_artist_scope_and_does_not_record_history(self):
        model = source("Features/Search/SearchViewModel.swift")
        retry = model[model.index("override func load()") : model.index("func loadHistoryIfNeeded()")]
        self.assertIn("currentRecordHistory = false", retry)
        self.assertIn("super.load()", retry)
        self.assertNotIn("search(", retry)

    def test_tag_sections_select_first_option_after_async_catalog_load(self):
        sheet = source("Features/Search/SearchFilterSheet.swift")
        self.assertIn(".onValueChange(of: catalog.tagSections.first?.id)", sheet)
        self.assertIn("selectedTagSectionID = firstID", sheet)

    def test_deleting_during_pagination_preserves_latest_visible_snapshot(self):
        for path, snapshot_type, revision_marker in (
            (
                "Features/History/OnlineWatchHistoryViewModel.swift",
                "OnlineWatchHistoryScreenSnapshot",
                "requestedHistoryRevision",
            ),
            (
                "Features/Playlists/UserVideoListViewModel.swift",
                "UserVideoListScreenSnapshot",
                "requestedFavoriteRevision",
            ),
        ):
            with self.subTest(path=path):
                model = source(path)
                self.assertIn("private var deletedVideoCodes = Set<String>()", model)
                self.assertIn("case .loadingMore(let current):", model)
                self.assertIn("snapshot.videos.indices.contains(index)", model)
                self.assertIn("deletedVideoCodes.formUnion(videoCodes)", model)
                self.assertIn(f"let latestExisting: {snapshot_type}?", model)
                self.assertIn("if case .loadingMore(let current) = state { return current }", model)
                self.assertIn("screenSnapshot.removing(videoCodes: Array(deletedVideoCodes))", model)
                self.assertIn(revision_marker, model)
                self.assertIn("videos.suffix(6).map(\\.id)", model)

    def test_following_destinations_are_not_inside_loaded_state_branch(self):
        view = source("Features/Following/FollowingView.swift")
        self.assertLess(view.index(".navigationDestination("), view.index("private func content("))
        body = view[view.index("private func content(") : view.index("// List must own individual list rows")]
        self.assertNotIn(".navigationDestination(", body)

    def test_cancelled_back_swipe_does_not_duplicate_tab_bar_acquisition(self):
        view = source("App/Navigation/TabBarHiddenModifier.swift")
        self.assertIn("func hidesTabBarOnAppear(_ isEnabled: Bool = true)", view)
        self.assertIn("guard !didAcquireHidden else { return }", view)
        self.assertIn("guard didAcquireHidden else { return }", view)
        self.assertLess(view.index("didAcquireHidden = true"), view.index("controller.acquireHidden(animated: true)"))
        self.assertLess(view.index("didAcquireHidden = false", view.index(".onDisappear")), view.index("controller.release(animated: true)"))

    def test_marquee_keeps_modal_pause_and_respects_reduced_motion(self):
        view = source("Core/UI/MarqueeText.swift")
        self.assertIn("if needsScroll && !isPaused && !reduceMotion", view)
        self.assertIn("minimumInterval: 1.0 / 30.0", view)
        self.assertIn("cache.countLimit = 512", view)
        self.assertIn(".truncationMode(.tail)", view)

    def test_download_throttle_retains_current_task_and_staging_checks(self):
        delegate = source("Features/Downloads/DownloadSessionDelegate.swift")
        model = source("Features/Downloads/DownloadManager.swift")
        throttle = delegate.index("now - previous < Self.progressDispatchInterval")
        self.assertLess(throttle, delegate.index("Task { @MainActor"))
        self.assertIn("if !isCompleteChunk", delegate)
        self.assertIn("lastProgressDispatch.removeValue(forKey: task.taskIdentifier)", delegate)
        self.assertIn("DownloadFileStore.stageDownload", delegate)
        self.assertIn("guard activeTasks[key]?.taskIdentifier == taskIdentifier", model)
        self.assertIn("DownloadFileStore.commitDownload", model)

    def test_detail_refresh_failure_retains_playback_and_initial_failure_page(self):
        model = source("Features/VideoDetail/VideoDetailViewModel.swift")
        refresh = model[model.index("func refresh(videoCode:"):model.index("private func loadVideo")]
        self.assertIn("flushPlaybackPosition()", refresh)
        self.assertNotIn("pendingPlaybackMillis = nil", refresh)
        self.assertNotIn("progressSavePolicy.reset()", refresh)
        self.assertIn("if case .loaded(let current) = state, current.videoCode == videoCode", model)
        self.assertIn("showActionMessage(message, kind: .failure)", model)
        self.assertIn("state = .failed(message)", model)
    def test_cloudflare_presentation_and_retry_are_cancellable(self):
        view = source("Features/Auth/Cloudflare/CloudflareChallengeView.swift")
        retry = source("Features/Auth/Cloudflare/CloudflareRetryCenter.swift")
        self.assertIn("UIHostingController(rootView: view)", view)
        self.assertIn("dismissAndFinish(outcome: outcome)", view)
        self.assertIn("CloudflareRetryCenter.signalFailed(reason: reason)", view)
        self.assertIn("withTaskCancellationHandler", retry)
        self.assertIn("waiters.removeValue(forKey: id)?.resume(throwing: CancellationError())", retry)
        self.assertIn("try await waitForResolution(url: url)", retry)

    def test_comments_use_local_composer_state_and_retry_reads(self):
        composer = source("Features/Comments/CommentComposerView.swift")
        view_model = source("Features/Comments/CommentViewModel.swift")
        replies = source("Features/Comments/CommentRepliesViewModel.swift")
        self.assertIn("@State private var text: String", composer)
        self.assertIn("let onSubmit: (String) async -> String?", composer)
        self.assertIn("submitTask?.cancel()", composer)
        self.assertIn("try await CloudflareRetryCenter.retryOnCloudflare", view_model)
        self.assertIn("func postComment(text: String) async -> String?", view_model)
        self.assertIn("func submitReply(to comment: CommentRow, text: String) async -> String?", replies)

    def test_login_completion_finishes_session_state_before_callback(self):
        login = source("Features/Auth/LoginView.swift")
        mine = source("Features/Account/MineViewModel.swift")
        self.assertLess(login.index("dismiss()"), login.index("callback()"))
        self.assertIn("Task.sleep(nanoseconds: 250_000_000)", login)
        self.assertIn("sessionTask?.cancel()", mine)
        self.assertIn("isCheckingLogin = false", mine)
        self.assertIn("errorMessage = nil", mine)

    def test_cache_clear_preserves_owned_directories_and_invalidates_size(self):
        cache = source("Core/Storage/CacheStorage.swift")
        self.assertNotIn("DataLoader", cache)
        self.assertIn('"com.apple.nsurlsessiond"', cache)
        self.assertIn('"com.github.kean.Nuke.Cache"', cache)
        self.assertIn('"WebKit"', cache)
        self.assertIn("sizeCache.invalidate()", cache)
        self.assertIn("func invalidate()", cache)
        self.assertIn(".isRegularFileKey", cache)

    def test_database_updates_are_atomic_and_session_cache_is_serialized(self):
        session = source_shared("session/SqlDelightSessionStore.kt")
        search = source_shared("search/SearchHistoryStore.kt")
        history = source_shared("history/WatchHistoryStore.kt")
        self.assertIn("private val lock = Mutex()", session)
        self.assertIn("cachedCookies", session)
        self.assertIn("override suspend fun clearCookiesByName", session)
        self.assertIn("database.transaction {", session)
        self.assertIn("database.transaction {", search)
        self.assertIn("database.transaction {", history)

    def test_backup_cdn_is_opt_in_and_rewrites_media_attributes_only(self):
        parser = source_shared("parser/KsoupHtmlParser.kt")
        cdn = source_shared("parser/BackupMediaCdn.kt")
        preferences = source_shared("preferences/PreferencesStore.kt")
        settings = source("Features/Settings/SettingsView.swift")
        self.assertIn("useBackupMediaCdn", preferences)
        self.assertIn("useBackupMediaCdn", settings)
        self.assertIn("rewriteMediaAttribute(\"img[src], video[src], source[src]\", \"src\")", parser)
        self.assertIn("rewriteMediaAttribute(\"video[poster]\", \"poster\")", parser)
        self.assertIn("withBackupMediaCdnHost", parser)
        self.assertNotIn("replaceBackupMediaCdnHostsInText", parser)
        self.assertNotIn("replaceBackupMediaCdnHostsInText", cdn)
        self.assertIn("1497203185.rsc.cdn77.org", cdn)


if __name__ == "__main__":
    unittest.main()
