# Independent display settings and compact filters

## User Input

Original:

```text
@继续上一轮会话任务 继续任务
```

English translation:

```text
Continue the task from the previous session.
```

This continues the eleven UI changes confirmed in the November 30 sessions. The user separately confirmed that the Mine pages remember their own settings, tag results do not share Show More settings, and navigation/back-button transition changes are excluded.

## Integrated changes

- Home section tag filters and search tags/brands use compact wrapping capsule chips. The four Home Section quick filters use capsules with press/selection feedback and respect Reduce Motion for that feedback.
- Home section titles can wrap. Show More navigation titles allow two lines while preserving the native back button.
- Selecting Home from another tab switches to Home; reselecting Home in a pushed page returns to the root; reselecting at the root requests the Home cover sheet. The original cover-settings buttons have been removed.
- Home retains width plus aspect ratio. Show More and tag results each have independent column-count plus aspect-ratio settings. The supported custom aspect-ratio range is now 0.25–4.0. Cover frames explicitly size the image to the selected frame so image intrinsic sizing does not impose the original 16:9 shape.
- Search results, watch later, favorites, playlist directory, each playlist's contents, online history, local history and downloads support list/grid display settings. Following gains list cover sizing. Window constraints affect the effective display without changing stored preferences during resizing.
- Watch later/favorites use stable keys independent of translated titles; playlist contents are keyed by listCode independently of the directory.
- Online history keeps the three sort controls outside the loading/error/content switch. Its missing popular-sort translation is supplied in Simplified Chinese, Traditional Chinese and English. Grid context deletion resolves the current item identity before converting to offsets.
- Related-video settings affect only TabletRelatedSidebar: landscape remains a resizable list; portrait remains a grid with adjustable columns. The outer scroll stack is lazy. The separate RelatedVideoGrid remains landscape two columns / portrait three columns, and series More keeps its default 128pt row cover.
- The unmeasured related-sidebar width now remains zero until measurement. Previously max(1, width - 24) turned the initial zero into one, temporarily forcing the portrait grid to one column. Grid layout and the settings sheet share the corrected width.
- The existing macOS workflow runs all three Python contract suites and the real Swift cover-sizing executable before building the app. This task's isolated validation branch is included in its push filter.

## Review and verification

- Recovered the original eleven-item list, explicit start confirmation, page-isolation decisions and excluded navigation-transition request from local read-only session history.
- Confirmed local HEAD and the fork's existing build baseline both point to 279649caf4f22cd156df54aacdefbd143f1b804d before integration.
- Ran the Python suites: home-section-filters 14/14, following-layout 7/7, display-settings 15/15, all passing. These are source/resource contracts, not Swift compilation or UI tests.
- Reviewed the final differences and the real call sites; parallel read-only reviews cover online history and the related-video sidebar.
- Extended the existing sidebar contract to preserve the unmeasured-width sentinel in both the grid and its settings.
- Swift cover-sizing tests reference the production implementation and cover independent scopes, the expanded ratio limits and bounded resize requests. They must run on macOS; they cannot run on this iPad.

## Attempts and limits

- Direct subagent calls with empty optional provider/model fields were rejected before starting. The reviews were successfully started using the fork tool without those overrides.
- This iPad has no Swift compiler, Xcode, Java or Gradle runtime. No local native build or device UI run is claimed.
- The source/resource checks must not be reported as a substitute for a successful macOS/Xcode build. Native CI status will be recorded in a follow-up log after the isolated validation branch is submitted.
- Original pre-existing Python __pycache__ directories are unrelated generated files and are excluded from the change.

## Device acceptance still needed

1. Test the three Home-tab selection paths on both modern and legacy TabView systems, including after pushing and popping a video page.
2. Drag aspect ratios across 16:9 to 2:1, 3:1 and 4:1 and down to 1:4 on Home, Show More and tag results; verify visible frame dimensions and independent reset behavior.
3. Check list/grid and size settings survive reopening each page, changing language, rotating and entering/leaving narrow split view. Check two same-title playlists remain independent.
4. Verify first-load/rapid sort changes/refresh/error states keep all online-history sort options visible; verify paginated append/retry and deletion in both layouts.
5. Scroll long result lists/grids and the related-video sidebar; inspect image requests and pagination behavior. Confirm the below-player related grid and series More remain unchanged.
6. Check download progress, pause/resume/retry, completed playback, and deletion in both layouts; check long filter labels and section titles at large Dynamic Type.
