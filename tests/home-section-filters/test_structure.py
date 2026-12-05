"""Static guards for home-section quick filters (no Xcode required).

Run: python3 -m unittest discover -s tests/home-section-filters -v
These check source/resource contracts, not Swift compilation or rendered UI.
"""
import json
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[2]
SEARCH = ROOT / "iosApp/Features/Search"


class HomeSectionFilterStructureTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.view = (SEARCH / "ArtistVideosView.swift").read_text()
        cls.bar = (SEARCH / "HomeSectionFilterBar.swift").read_text()
        cls.model = (SEARCH / "SearchViewModel.swift").read_text()
        cls.pagination = (ROOT / "iosApp/Core/UI/PaginatedViewModel.swift").read_text()

    def test_bar_is_above_results_and_scoped_to_home_sections(self):
        self.assertIn('.safeAreaInset(edge: .top, spacing: 0)', self.view)
        self.assertRegex(self.view, r'if isHomeSection \{\s+HomeSectionFilterBar\(')
        self.assertIn('if case .homeSection = mode', self.view)

    def test_four_controls_are_present_in_website_order(self):
        positions = [self.bar.index(f'homeSection.filter.{key}')
                     for key in ('tags', 'sort', 'date', 'duration')]
        self.assertEqual(positions, sorted(positions))
        self.assertEqual(self.bar.count('.accessibilityIdentifier('), 2)
        for key in ('sort', 'releaseDate', 'duration'):
            self.assertIn('\\SearchFilterState.' + key, self.bar)

    def test_title_is_leading_without_replacing_system_back_button(self):
        self.assertIn('.navigationTitle(isHomeSection ? "" : title)', self.view)
        self.assertIn('ToolbarItem(placement: .navigationBarLeading)', self.view)
        self.assertNotIn('.navigationBarBackButtonHidden', self.view)
        self.assertIn('.toolbar(.visible, for: .navigationBar)', self.view)

    def test_filter_change_preserves_section_and_does_not_record_history(self):
        self.assertIn('var updated = filters', self.bar)
        self.assertIn('updated[keyPath: keyPath] = option', self.bar)
        self.assertIn('filters != viewModel.filters', self.view)
        self.assertIn('viewModel.applyHomeSectionFilters(filters)', self.view)
        self.assertIn('search(keyword: currentKeyword, filters: filters, recordHistory: false)', self.model)
        self.assertIn('openHomeSection(request, catalog: SearchOptionCatalog.shared)', self.view)

    def test_tags_use_local_draft_and_explicit_apply(self):
        self.assertIn('_draft = State(initialValue: initialFilters)', self.bar)
        self.assertIn('draft.tags.insert(option)', self.bar)
        self.assertIn('draft.tags.remove(option)', self.bar)
        self.assertIn('Button("取消") { dismiss() }', self.bar)
        self.assertIn('onApply(draft)', self.bar)
        self.assertIn('draft.broad = false', self.bar)

    def test_retry_keeps_applied_filters(self):
        self.assertIn('Button("重试") {\n                    retryLoad()', self.view)
        self.assertIn('if isHomeSection {\n            viewModel.load()', self.view)

    def test_first_page_replaces_stale_pages(self):
        self.assertIn('appendingTo: page == 1 ? nil : existingSnapshot', self.model)

    def test_cloudflare_retry_keeps_page_and_generation(self):
        self.assertIn('requestedPage: page', self.model)
        self.assertIn('let page = requestedPage ?? existingSnapshot?.page ?? 1', self.pagination)
        self.assertIn('let generation = requestGeneration\n            Task', self.pagination)
        self.assertIn('guard generation == requestGeneration, !Task.isCancelled else { return }', self.pagination)
        self.assertIn('if resolved {', self.pagination)
        self.assertIn('generation: generation, error: error)', self.pagination)
        self.assertIn('applyLoadError(error, appendingTo: existingSnapshot, requestedPage: page)', self.pagination)

    def test_refresh_failure_restores_visible_pagination(self):
        self.assertIn('currentPage = existingSnapshot.page', self.pagination)
        self.assertIn('hasNextPage = existingSnapshot.hasNext', self.pagination)

    def test_home_feed_renders_before_optional_rails_load(self):
        home = (ROOT / 'iosApp/Features/Home/HomeViewModel.swift').read_text()
        primary = home.index('state = .loaded(HomeScreenSnapshot(snapshot))')
        optional = home.index('homeFeature.loadOptionalHomeSections()')
        self.assertLess(primary, optional)
        self.assertIn('optional rails may fail silently', home)

    def test_cancelling_a_paginated_request_invalidates_its_generation(self):
        cancel = self.pagination[
            self.pagination.index('func cancelLoading()'):self.pagination.index('func resetPaginationToIdle()')
        ]
        self.assertIn('requestGeneration += 1', cancel)
        self.assertIn('if hideTabBarWhenShown { viewModel.cancelLoading() }',
                      (ROOT / 'iosApp/Features/Playlists/UserVideoListView.swift').read_text())
        self.assertIn('if hideTabBarWhenShown { viewModel.cancelLoading() }',
                      (ROOT / 'iosApp/Features/History/OnlineWatchHistoryView.swift').read_text())

    def test_website_more_link_is_forwarded_without_guessing_defaults(self):
        self.assertIn('SearchFilterState.websiteLink(moreURL, catalog: catalog)', self.model)
        options = (SEARCH / 'SearchFilterOptions.swift').read_text()
        self.assertIn('components.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%20")', options)
        self.assertIn('state.genre = option(value("genre"), in: catalog.genres)', options)
        self.assertIn('state.tags = choices("tags"', options)
        self.assertIn('case "newAnimeTrailer":', options)
        self.assertIn('searchKey: "新番預告"', options)
        home = (ROOT / 'iosApp/Features/Home/HomeView.swift').read_text()
        self.assertIn('moreURL: section.moreURL', home)
        snapshot = (ROOT / 'iosApp/Features/Home/HomeViewModel.swift').read_text()
        self.assertIn('moreURL: section.moreUrl', snapshot)

    def test_trailer_is_a_real_genre_in_the_catalog(self):
        genres = json.loads((SEARCH / 'SearchOptions/genre.json').read_text())
        self.assertIn('新番預告', [x['search_key'] for x in genres])

    def test_captured_website_links_are_supported_by_option_catalogs(self):
        from urllib.parse import urlsplit, parse_qs
        fixture = json.loads((ROOT / 'tests/home-section-filters/website-more-links.json').read_text())
        self.assertEqual(len(fixture['links']), 25)
        options = SEARCH / 'SearchOptions'
        sorts = {x['search_key'] for x in json.loads((options / 'sort_option.json').read_text())}
        for row in fixture['links']:
            site = row['site']
            catalog = 'genre_av' if site == 'javchu.com' else 'genre'
            genres = {x['search_key'] for x in json.loads((options / f'{catalog}.json').read_text())}
            query = parse_qs(urlsplit(row['url']).query)
            for genre in query.get('genre', []):
                self.assertIn(genre, genres)
            for sort in query.get('sort', []):
                self.assertIn(sort, sorts)
        trailer = parse_qs(urlsplit(fixture['links'][-1]['url']).query)
        self.assertEqual(trailer, {'genre': ['新番預告']})

    def test_small_screens_and_accessibility_have_adaptive_columns(self):
        self.assertIn('horizontalSizeClass == .regular ? 4 : 2', self.bar)
        self.assertIn('dynamicTypeSize.isAccessibilitySize ? 1', self.bar)

    def test_catalogs_have_canonical_search_keys(self):
        options = SEARCH / 'SearchOptions'
        required = {
            'sort_option': {'最新上市', '最新上傳', '他們在看', '本日排行', '本月排行'},
            'release_date': {'過去 24 小時', '過去 1 週', '過去 1 年'},
            'duration': {'1 分鐘 +', '10 分鐘 +', '0 - 10 分鐘'},
        }
        for name, expected in required.items():
            rows = json.loads((options / f'{name}.json').read_text())
            keys = [row['search_key'] for row in rows]
            self.assertEqual(len(keys), len(set(keys)))
            self.assertTrue(expected.issubset(set(keys)), name)
        tags = json.loads((options / 'tags.json').read_text())
        self.assertTrue(tags)
        self.assertTrue(all(tag.get('search_key') for group in tags.values() for tag in group))


if __name__ == '__main__':
    unittest.main()
