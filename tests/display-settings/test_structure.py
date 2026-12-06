"""Regression contracts for independent display settings and persistent controls.

Run with stdlib Python on iOS or CI. These source/resource checks do not run
SwiftUI; production sizing code is exercised by tests/cover-sizing on macOS.
"""
import json
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]


def source(path):
    return (ROOT / "iosApp" / path).read_text()


def body(text, declaration):
    start = text.index("{", text.index(declaration)) + 1
    depth = 1
    tokens = re.compile(r'//[^\n]*|/\*.*?\*/|"(?:\\.|[^"\\])*"|[{}]', re.S)
    for token in tokens.finditer(text, start):
        if token.group() == "{":
            depth += 1
        elif token.group() == "}":
            depth -= 1
            if depth == 0:
                return text[start:token.start()]
    raise AssertionError(f"Unclosed declaration: {declaration}")


def unique_pairs(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise AssertionError(f"Duplicate resource key: {key}")
        result[key] = value
    return result


class DisplaySettingsContracts(unittest.TestCase):
    def test_fixed_pages_use_separate_persistent_preferences(self):
        pages = {
            "Features/History/OnlineWatchHistoryView.swift": "mine.online-history",
            "Features/History/WatchHistoryView.swift": "mine.local-history",
            "Features/Downloads/DownloadsView.swift": "mine.downloads",
            "Features/Playlists/UserPlaylistView.swift": "mine.playlist-directory",
        }
        all_keys = []
        for path, prefix in pages.items():
            text = source(path)
            with self.subTest(page=path):
                for suffix in ("layout", "columns", "list-cover-width"):
                    key = f"{prefix}.{suffix}"
                    self.assertIn(f'@AppStorage("{key}")', text)
                    all_keys.append(key)
                self.assertIn('.tag("list")', text)
                self.assertIn('.tag("grid")', text)
                if "History" in path:
                    self.assertIn(".refreshable", text)
        self.assertEqual(len(all_keys), len(set(all_keys)))

    def test_watch_later_and_favorites_do_not_depend_on_translated_titles(self):
        mine = source("Features/Account/MineView.swift")
        lists = source("Features/Playlists/UserVideoListView.swift")
        self.assertIn('persistenceKey: "watch-later"', mine)
        self.assertIn('persistenceKey: "favorites"', mine)
        self.assertIn('"mine.video-list.\\(persistenceKey)"', lists)
        self.assertNotIn('"mine.video-list.\\(title)"', lists)

    def test_playlist_directory_and_contents_have_separate_stable_keys(self):
        directory = source("Features/Playlists/UserPlaylistView.swift")
        contents = source("Features/Playlists/UserVideoListView.swift")
        self.assertIn('"mine.playlist-directory.layout"', directory)
        self.assertIn('persistenceKey: playlist.listCode', directory)
        self.assertIn('"mine.playlist-contents.\\(persistenceKey ?? title)"', contents)
        self.assertIn('.tag("list")', contents)
        self.assertIn('.tag("grid")', contents)

    def test_following_and_search_keep_their_own_size_preferences(self):
        following = source("Features/Following/FollowingView.swift")
        search = source("Features/Search/SearchView.swift")
        self.assertIn('"following_updates_list_cover_width"', following)
        for key in ("search_results_layout", "search_results_grid_columns", "search_results_list_cover_width"):
            self.assertIn(f'@AppStorage("{key}")', search)
            self.assertNotIn(f'"{key}"', following)
        row = source("Features/Search/SearchResultRow.swift")
        self.assertIn("coverWidth", row)
        self.assertIn("coverHeight", row)

    def test_lists_measure_label_space_and_scale_the_text_reserve(self):
        pages = (
            "Features/History/OnlineWatchHistoryView.swift",
            "Features/History/WatchHistoryView.swift",
            "Features/Downloads/DownloadsView.swift",
            "Features/Playlists/UserPlaylistView.swift",
            "Features/Playlists/UserVideoListView.swift",
            "Features/Following/FollowingView.swift",
            "Features/Search/SearchView.swift",
        )
        for path in pages:
            text = source(path)
            with self.subTest(page=path):
                self.assertIn("@ScaledMetric(relativeTo: .body)", text)
                self.assertIn("ListCoverWidthControl(", text)
                self.assertIn("measuredRowWidth: listRowContentWidth", text)
                self.assertIn("minimumTextWidth: listMinimumTextWidth", text)
                self.assertIn(".onPreferenceChange(ListCoverRowWidthPreferenceKey.self) { listRowContentWidth = $0 }", text)
                row = source("Features/Search/SearchResultRow.swift") if "SearchView" in path else text
                self.assertIn(".measureListCoverRowWidth()", row)
        search_row = source("Features/Search/SearchResultRow.swift")
        self.assertLess(search_row.index(".measureListCoverRowWidth()"), search_row.index(".videoCardSurface()"))
        sizing = source("Core/UI/VideoCoverSizing.swift")
        control = body(sizing, "struct ListCoverWidthControl:")
        self.assertIn("listCoverWidthRange: ClosedRange<Double> = 64...640", sizing)
        self.assertIn('Text("当前 \\(Int(sliderWidth.rounded())) pt")', control)
        self.assertIn('Text("最大 \\(Int(controlRange.upperBound.rounded())) pt")', control)
        self.assertIn('Text("当前显示 \\(Int(clampedWidth.rounded())) pt（受空间限制）")', control)
        self.assertIn("if isClampedForLayout", control)

    def test_download_budget_keeps_the_button_and_its_gap(self):
        text = source("Features/Downloads/DownloadsView.swift")
        width = body(text, "private func effectiveListWidth(")
        self.assertIn("44 + VideoCoverSizing.listRowSpacing", width)
        self.assertIn("hasDownloadButton ?? manager.items.contains", width)
        rows = body(text, "private func list(")
        self.assertIn("hasDownloadButton: true", rows)
        self.assertIn("hasDownloadButton: false", rows)
        self.assertIn("item.isFinished ? finishedCoverWidth : coverWidth", rows)
        self.assertIn(".frame(width: 44, height: 44)", body(text, "private var toggleButton:"))

    def test_width_bindings_read_preferences_instead_of_effective_widths(self):
        for path in (
            "Features/History/OnlineWatchHistoryView.swift",
            "Features/Search/SearchView.swift",
            "Features/VideoDetail/RelatedVideoComponents.swift",
        ):
            text = source(path)
            declaration = "private var thumbnailWidthBinding:" if "RelatedVideo" in path else "private var listCoverWidthBinding:"
            binding = body(text, declaration)
            with self.subTest(page=path):
                self.assertIn("normalizedPreferredListCoverWidth", binding)
                self.assertNotIn("effective", binding)
                self.assertNotIn("containerWidth", binding)
        sizing = source("Core/UI/VideoCoverSizing.swift")
        control = body(sizing, "struct ListCoverWidthControl:")
        for path in (
            "Features/History/WatchHistoryView.swift",
            "Features/Downloads/DownloadsView.swift",
            "Features/Playlists/UserPlaylistView.swift",
            "Features/Playlists/UserVideoListView.swift",
            "Features/Following/FollowingView.swift",
        ):
            text = source(path)
            with self.subTest(page=path):
                self.assertIn("ListCoverWidthControl(", text)
                self.assertIn("normalizedPreferredListCoverWidth(value", control)
                self.assertIn("value = VideoCoverSizing.normalizedPreferredListCoverWidth($0", control)

    def test_related_preference_default_and_render_budget_use_the_same_normalization(self):
        text = source("Features/VideoDetail/RelatedVideoComponents.swift")
        preferred = body(text, "static func preferredLandscapeThumbnailWidth(")
        effective = body(text, "static func effectiveLandscapeThumbnailWidth(")
        sheet = body(text, "private struct RelatedVideoSettingsSheet:")
        sidebar = body(text, "struct TabletRelatedSidebar:")
        self.assertIn("defaultLandscapeThumbnailWidth", preferred)
        self.assertIn("minimumWidth: minimumThumbnailWidth", preferred)
        self.assertIn("storedWidth: preferredLandscapeThumbnailWidth(storedWidth)", effective)
        self.assertIn("horizontalInsets: 32", effective)
        # Cover, text, and the trailing Spacer introduce two HStack gaps.
        self.assertIn("spacing: VideoCoverSizing.listRowSpacing * 2", effective)
        self.assertIn("minimumTextWidth: listMinimumTextWidth", sheet)
        self.assertIn("minimumTextWidth: listMinimumTextWidth", sidebar)
        self.assertIn("RelatedVideoPreferenceKey.preferredLandscapeThumbnailWidth(storedLandscapeThumbnailWidth)", sheet)

    def test_online_sort_control_survives_every_loading_state(self):
        text = source("Features/History/OnlineWatchHistoryView.swift")
        content = body(text, "private func content(")
        states = body(text, "private func historyContent(")
        self.assertIn('Picker("排序", selection: sortBinding)', content)
        self.assertIn("SortMode.allCases", content)
        self.assertIn("historyContent(containerWidth:", content)
        self.assertNotIn("switch viewModel.state", content)
        self.assertIn("switch viewModel.state", states)
        self.assertNotIn('Picker("排序"', states)
        model = source("Features/History/OnlineWatchHistoryViewModel.swift")
        self.assertIn("generation == currentGeneration", model)

    def test_related_series_sheet_has_independent_list_and_grid_settings(self):
        text = source("Features/VideoDetail/RelatedVideoComponents.swift")
        series = body(text, "private struct SeriesVideosSheet:")
        settings = body(text, "private struct SeriesVideosSettingsSheet:")
        self.assertIn('static let layout = "video_detail_series_layout"', text)
        self.assertIn('static let listCoverWidth = "video_detail_series_list_cover_width"', text)
        self.assertIn('static let gridColumnCount = "video_detail_series_grid_column_count"', text)
        self.assertIn('@AppStorage(SeriesVideoPreferenceKey.layout)', series)
        self.assertIn('if layout == "grid"', series)
        self.assertIn("RelatedVideoCard(", series)
        self.assertIn("TabletRelatedVideoRow(", series)
        self.assertIn('Picker("显示方式", selection: $layout)', settings)
        self.assertIn("ListCoverWidthControl(", settings)
        self.assertIn("Stepper(value: gridColumnBinding", settings)
        self.assertIn("onSelectVideo(video.videoCode)", series)
        self.assertIn("maximumLandscapeThumbnailWidth", text)

    def test_all_constrained_list_controls_use_the_dynamic_space_ceiling(self):
        pages = (
            "Features/Downloads/DownloadsView.swift",
            "Features/Following/FollowingView.swift",
            "Features/History/OnlineWatchHistoryView.swift",
            "Features/History/WatchHistoryView.swift",
            "Features/Playlists/UserPlaylistView.swift",
            "Features/Playlists/UserVideoListView.swift",
            "Features/Search/SearchView.swift",
        )
        for path in pages:
            with self.subTest(page=path):
                self.assertIn("maximumEffectiveListCoverWidth", source(path))
                self.assertIn("maximumWidth:", source(path))

    def test_online_context_delete_resolves_current_identity(self):
        text = source("Features/History/OnlineWatchHistoryView.swift")
        deletion = body(text, "private func delete(")
        self.assertIn("viewModel.state", deletion)
        self.assertIn(".firstIndex(where:", deletion)
        self.assertIn("video.id", deletion)
        self.assertNotIn("from snapshot:", text)
        self.assertIn(".deleteDisabled(isLoadingMore)", body(text, "private func list("))
        self.assertIn(".disabled(isLoadingMore)", body(text, "private func grid("))
        lists = source("Features/Playlists/UserVideoListView.swift")
        self.assertIn(".deleteDisabled(viewModel.state.isLoading)", body(lists, "private func videoRows("))
        self.assertIn(".disabled(viewModel.state.isLoading)", body(lists, "private func grid("))

    def test_paged_grids_remain_lazy_and_use_their_pagination_policy(self):
        for path, declaration, prefetch_model in (
            ("Features/Search/SearchView.swift", "private func resultGrid(", None),
            ("Features/History/OnlineWatchHistoryView.swift", "private func grid(", "Features/History/OnlineWatchHistoryViewModel.swift"),
            ("Features/Playlists/UserVideoListView.swift", "private func grid(", "Features/Playlists/UserVideoListViewModel.swift"),
        ):
            with self.subTest(page=path):
                grid = body(source(path), declaration)
                self.assertIn("ScrollView", grid)
                self.assertIn("LazyVStack", grid)
                self.assertIn("LazyVGrid", grid)
                self.assertIn("loadMoreIfNeeded(currentItemID:", grid)
                if prefetch_model:
                    self.assertNotIn("if video.id == snapshot.videos.last?.id", grid)
                    self.assertIn("var loadMoreTriggerIDs:", source(prefetch_model))
                    self.assertIn("videos.suffix(6)", source(prefetch_model))
                else:
                    self.assertIn("last?.id", grid)

    def test_settings_only_constructs_component_slider_for_an_adjustable_range(self):
        text = source("Features/Settings/SettingsView.swift")
        section = body(text, "private var playbackSettingsSection:")
        control = section[section.index('Text("播放器组件大小")'):section.index("if playerTransportPosition ==")]
        adjustable = body(control, "if scaleRange.lowerBound < scaleRange.upperBound")
        self.assertIn("let scaleRange = componentScaleRange", section)
        slider = "Slider(value: normalizedPlayerScale($playerControlScale, range: scaleRange), in: scaleRange, step: 0.05)"
        self.assertEqual(control.count("Slider("), 1)
        self.assertIn(slider, adjustable)
        self.assertIn('Text("当前播放空间不足以继续放大组件。")', control)

    def test_tag_grid_reads_independent_columns_and_ratio(self):
        text = source("Features/Search/ArtistVideosView.swift")
        self.assertIn("@AppStorage(VideoCoverSizing.tagResultsAspectRatioKey)", text)
        self.assertIn("@AppStorage(VideoCoverSizing.tagResultsGridColumnCountKey)", text)
        self.assertIn("if isTagPage { return .tagResults }", text)
        self.assertIn("storedRatio = storedTagCoverRatio", text)
        self.assertIn("columnCount: isTagPage ? storedTagColumnCount : storedColumnCount", text)
        settings = source("Features/Settings/VideoCoverSettingsView.swift")
        self.assertIn("case .tagResults:", settings)
        self.assertIn("storedTagResultsColumnCount = count", settings)
        self.assertIn("scope.aspectRatioKey", settings)

    def test_home_reselection_uses_root_only_action(self):
        app = source("App/Han1meViewerApp.swift")
        home = source("Features/Home/HomeView.swift")
        helper = source("App/Navigation/PopToRootOnSignal.swift")
        self.assertIn("homeTabIsReselection = selectedTab == .home", app)
        self.assertEqual(app.count("isTabReselection: homeTabIsReselection"), 2)
        self.assertIn("if isTabReselection", home)
        self.assertIn("onRootSelection:", home)
        self.assertNotIn("coverSettingsButton", home)
        self.assertEqual(home.count(".sheet(isPresented: $showingCoverSettings)"), 1)
        action = body(helper, "func popNavigationToRoot(")
        self.assertIn("nav.viewControllers.count > 1", action)
        self.assertIn("nav.popToRootViewController(animated: true)", action)
        self.assertIn("else if nav.transitionCoordinator == nil", action)
        self.assertIn("nav.presentedViewController == nil", action)
        self.assertLess(action.index("popToRootViewController"), action.index("onRootSelection?()"))

    def test_five_tab_roots_omit_repeated_titles_and_large_title_space(self):
        home = source("Features/Home/HomeView.swift")
        following = source("Features/Following/FollowingView.swift")
        favorites = source("Features/Playlists/UserVideoListView.swift")
        history = source("Features/History/OnlineWatchHistoryView.swift")
        mine = source("Features/Account/MineView.swift")
        self.assertNotIn("largeHomeTitle", home)
        self.assertNotIn("inlineHomeTitle", home)
        self.assertNotIn('Text("首页")', home)
        self.assertIn('.navigationTitle("")', following)
        self.assertIn('.navigationTitle("")', mine)
        self.assertIn('.navigationTitle(hideTabBarWhenShown ? title : "")', favorites)
        self.assertIn('.navigationTitle(hideTabBarWhenShown ? "在线历史" : "")', history)
        self.assertIn('.navigationBarTitleDisplayMode(hideTabBarWhenShown ? .large : .inline)', favorites)
        self.assertIn('.navigationBarTitleDisplayMode(hideTabBarWhenShown ? .large : .inline)', history)
        self.assertIn('.padding(.top, hideTabBarWhenShown ? 8 : 0)', history)
        self.assertIn('hideTabBarWhenShown: false', source("App/Han1meViewerApp.swift"))

    def test_shared_cover_frame_is_controlled_by_selected_ratio(self):
        cover = source("Core/UI/VideoCardStyle.swift")
        self.assertIn("GeometryReader { geometry in", cover)
        self.assertIn(".frame(width: geometry.size.width, height: geometry.size.height)", cover)
        self.assertIn(".aspectRatio(customAspectRatio ?? layout.aspectRatio, contentMode: .fit)", cover)
        sizing = source("Core/UI/VideoCoverSizing.swift")
        self.assertIn("aspectRatioRange: ClosedRange<Double> = 0.25...4.0", sizing)

    def test_capsules_keep_draft_selection_and_reduce_motion_support(self):
        bar = source("Features/Search/HomeSectionFilterBar.swift")
        filters = source("Features/Search/SearchFilterSheet.swift")
        self.assertIn("TagChipFlowLayout(", bar)
        self.assertIn("draft.tags.insert(option)", bar)
        self.assertIn("draft.tags.remove(option)", bar)
        self.assertIn("onApply(draft)", bar)
        self.assertIn("configuration.isPressed", bar)
        self.assertIn("accessibilityReduceMotion", bar)
        chip = body(filters, "struct SearchTagChip:")
        self.assertIn("Capsule", chip)
        self.assertIn("accessibilityReduceMotion", chip)

    def test_related_sidebar_exposes_persistent_list_and_grid_modes(self):
        text = source("Features/VideoDetail/RelatedVideoComponents.swift")
        sidebar = body(text, "struct TabletRelatedSidebar:")
        settings = body(text, "private struct RelatedVideoSettingsSheet:")
        self.assertIn('@AppStorage(RelatedVideoPreferenceKey.sidebarLayout)', sidebar)
        self.assertIn('static let sidebarLayout = "video_detail_related_sidebar_layout"', text)
        self.assertIn('static let defaultSidebarLayout = "list"', text)
        self.assertIn('if sidebarLayout == "grid"', sidebar)
        self.assertIn("LazyVGrid(", sidebar)
        self.assertIn("TabletRelatedVideoRow(", sidebar)
        self.assertIn("coverLayout: coverLayout", sidebar)
        self.assertIn('Picker("显示方式", selection: $sidebarLayout)', settings)
        self.assertIn('Text("列表").tag("list")', settings)
        self.assertIn('Text("网格").tag("grid")', settings)
        self.assertIn("ListCoverWidthControl(", settings)
        self.assertIn("Stepper(value: gridColumnCountBinding", settings)
        self.assertIn("sidebarLayout = RelatedVideoPreferenceKey.defaultSidebarLayout", settings)
        self.assertIn("storedPortraitGridColumnCount = RelatedVideoPreferenceKey.automaticGridColumnCount", settings)
        self.assertIn("RelatedVideoPreferenceKey.effectiveLandscapeThumbnailWidth(", sidebar)
        self.assertIn("coverLayout: coverLayout", text)
        self.assertIn("heightLimitedListCoverWidth(rowWidth, aspectRatio: coverLayout.aspectRatio)", text)
        self.assertIn("coverLayout: VideoCoverLayout = .landscape", text)
        self.assertIn("ScrollView {\n            LazyVStack", sidebar)
        # Preserve the unmeasured sentinel and use the same content width as the rendered grid.
        width = body(sidebar, "private var gridContentWidth:")
        self.assertIn("containerWidth > 0 else { return 0 }", width)
        self.assertIn("containerWidth: gridContentWidth", sidebar)
        self.assertIn("containerWidth: containerWidth", sidebar)
        settings_grid_width = body(settings, "private var gridContentWidth:")
        self.assertIn("containerWidth > 0 else { return 0 }", settings_grid_width)
        self.assertIn("containerWidth - 24", settings_grid_width)
        settings_columns = body(settings, "private var effectiveGridColumnCount:")
        self.assertIn("containerWidth: gridContentWidth", settings_columns)

    def test_non_sidebar_related_grid_keeps_existing_layout(self):
        grid = body(source("Features/VideoDetail/RelatedVideoComponents.swift"), "struct RelatedVideoGrid:")
        self.assertIn("LazyVGrid", grid)
        self.assertIn("coverLayout == .hanimePortrait ? 3 : 2", grid)
        self.assertNotIn("TabletRelatedVideoRow(", grid)

    def test_section_titles_can_wrap_without_custom_back_buttons(self):
        grid = source("Features/Search/ArtistVideosView.swift")
        home = source("Features/Home/HomeView.swift")
        toolbar = body(grid, ".toolbar {")
        self.assertIn(".lineLimit(2)", toolbar)
        self.assertIn(".layoutPriority(1)", toolbar)
        self.assertNotIn(".navigationBarBackButtonHidden", grid)
        self.assertRegex(home, r'Text\(section.title\)[\s\S]{0,250}\.lineLimit\(2\)')

    def test_resources_are_valid_and_online_sort_key_is_translated(self):
        resources = {}
        for name in ("Localizable.xcstrings", "VideoCover.xcstrings"):
            resources[name] = json.loads((ROOT / "iosApp" / name).read_text(), object_pairs_hook=unique_pairs)
        popular = resources["Localizable.xcstrings"]["strings"]["online_history.sort.popular"]["localizations"]
        for language in ("zh-Hans", "zh-Hant", "en"):
            self.assertTrue(popular[language]["stringUnit"]["value"])
        self.assertIn("标签结果封面", resources["VideoCover.xcstrings"]["strings"])
        for key in (
            "当前 %lld pt",
            "最大 %lld pt",
            "当前显示 %lld pt（受空间限制）",
            "当前 %lld pt；最大 %lld pt",
            "列表封面大小",
            "缩略图宽度",
            "显示方式",
            "列表",
            "网格",
            "网格列数",
            "%lld 列",
            "%lld 列（当前 %lld 列）",
        ):
            with self.subTest(localization=key):
                localizations = resources["Localizable.xcstrings"]["strings"][key]["localizations"]
                self.assertEqual(set(localizations), {"en", "zh-Hans", "zh-Hant"})
                for language in ("en", "zh-Hans", "zh-Hant"):
                    self.assertTrue(localizations[language]["stringUnit"]["value"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
