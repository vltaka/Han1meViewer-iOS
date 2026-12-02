import SwiftUI

// Compile this file WITH the production VideoCoverSizing.swift on the macOS
// build runner. These checks exercise the real implementation, not a copy.
var checks = 0

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    precondition(condition(), message)
    checks += 1
}

func close(_ actual: CGFloat, _ expected: CGFloat) -> Bool {
    abs(actual - expected) < 0.0001
}

expect(VideoCoverScope.home.widthKey == VideoCoverSizing.homeWidthKey, "Home width must use its dedicated key")
expect(VideoCoverScope.homeSection.widthKey == VideoCoverSizing.gridWidthKey, "Show More legacy width key must remain scoped")
expect(VideoCoverScope.artist.widthKey == nil, "Artist settings must not reuse a cover-width key")
expect(VideoCoverScope.tagResults.widthKey == nil, "Tag results must not reuse a cover-width key")
expect(VideoCoverScope.home.aspectRatioKey == VideoCoverSizing.homeAspectRatioKey, "Home ratio must have its own key")
expect(VideoCoverScope.homeSection.aspectRatioKey == VideoCoverSizing.gridAspectRatioKey, "Show More ratio must have its own key")
expect(VideoCoverScope.artist.aspectRatioKey == VideoCoverSizing.artistAspectRatioKey, "Artist ratio must have its own key")
expect(VideoCoverScope.tagResults.aspectRatioKey == VideoCoverSizing.tagResultsAspectRatioKey, "Tag results ratio must have its own key")
let scopedPreferenceKeys = [
    VideoCoverScope.home.widthKey!, VideoCoverScope.home.aspectRatioKey,
    VideoCoverScope.homeSection.widthKey!, VideoCoverScope.homeSection.columnCountKey!, VideoCoverScope.homeSection.aspectRatioKey,
    VideoCoverScope.artist.columnCountKey!, VideoCoverScope.artist.aspectRatioKey,
    VideoCoverScope.tagResults.columnCountKey!, VideoCoverScope.tagResults.aspectRatioKey
]
expect(Set(scopedPreferenceKeys).count == scopedPreferenceKeys.count, "Home, Show More, Artist and Tag Results preferences must be isolated")
expect(VideoCoverScope.home.showsCoverWidth && !VideoCoverScope.home.usesColumnCountControl, "Home must expose cover width without a column-count control")
expect(!VideoCoverScope.homeSection.showsCoverWidth && VideoCoverScope.homeSection.usesColumnCountControl, "Show More must expose its column-count control")
expect(!VideoCoverScope.artist.showsCoverWidth && !VideoCoverScope.artist.usesColumnCountControl, "Artist must use its dedicated adaptive column control")
expect(!VideoCoverScope.tagResults.showsCoverWidth && VideoCoverScope.tagResults.usesColumnCountControl, "Tag Results must expose its column-count control")
expect(VideoCoverScope.homeSection.columnCountKey == VideoCoverSizing.gridColumnCountKey, "Show More columns must have their own key")
expect(VideoCoverScope.artist.columnCountKey == VideoCoverSizing.artistGridColumnCountKey, "Artist columns must have a dedicated key")
expect(VideoCoverScope.tagResults.columnCountKey == VideoCoverSizing.tagResultsGridColumnCountKey, "Tag Results columns must have a dedicated key")
expect(VideoCoverSizing.defaultArtistGridColumnCount == VideoCoverSizing.automaticGridColumnCount, "Artist default must preserve adaptive columns")
expect(VideoCoverSizing.flexibleGridColumns(columnCount: 4, spacing: 12).count == 4, "Explicit grid columns must be honored")
expect(VideoCoverSizing.flexibleGridColumns(columnCount: 99, spacing: 12).count == VideoCoverSizing.maximumGridColumnCount, "Grid column count must be bounded")
expect(close(
    VideoCoverSizing.originalGridCoverWidth(containerWidth: 390, columnCount: 3, spacing: 12),
    (390 - 32 - 24) / 3 - 16
), "Artist cover width must match the chosen column count")

let landscape = CGFloat(16.0 / 9.0)
let portrait = CGFloat(268.0 / 394.0)
expect(close(VideoCoverSizing.coverWidth(storedWidth: 0, originalWidth: 184, containerWidth: 1024), 184), "Reset must preserve the original home width")
expect(VideoCoverSizing.effectiveGridColumnCount(storedCount: 3, containerWidth: 390, spacing: 10) == 3, "Default phone portrait grid must retain three columns")
expect(VideoCoverSizing.boundedGridColumnCount(0) == 1, "Column count must not fall below one")
expect(VideoCoverSizing.boundedGridColumnCount(99) == 9, "Column count must not exceed nine")
expect(VideoCoverSizing.gridColumnCountRange == 1...9, "Grid column setting must expose counts one through nine")
expect(VideoCoverSizing.coverSizeStepPercentage == 5, "Cover size buttons must step by five percentage points")
let increasedCoverWidth = VideoCoverSizing.adjustedCoverWidth(
    currentWidth: 184,
    percentageDelta: VideoCoverSizing.coverSizeStepPercentage,
    originalWidth: 184,
    containerWidth: 1024
)
expect(close(increasedCoverWidth, 193.2), "Increasing cover size must add five percent of the original width")
let decreasedCoverWidth = VideoCoverSizing.adjustedCoverWidth(
    currentWidth: 184,
    percentageDelta: -VideoCoverSizing.coverSizeStepPercentage,
    originalWidth: 184,
    containerWidth: 1024
)
expect(close(decreasedCoverWidth, 174.8), "Decreasing cover size must subtract five percent of the original width")
expect(
    close(VideoCoverSizing.adjustedCoverWidth(
        currentWidth: 976,
        percentageDelta: VideoCoverSizing.coverSizeStepPercentage,
        originalWidth: 184,
        containerWidth: 1024
    ), 976),
    "Cover size steps must stay within the available width"
)
expect(close(VideoCoverSizing.coverWidth(storedWidth: 0, originalWidth: 80, containerWidth: 320), 80), "Original narrow portrait covers must not be enlarged on reset")
expect(close(VideoCoverSizing.aspectRatio(storedRatio: 0, originalRatio: portrait), portrait), "Reset must retain the original category ratio")
expect(close(VideoCoverSizing.aspectRatio(storedRatio: 0.1, originalRatio: landscape), 0.25), "Custom ratio must respect the lower bound")
expect(close(VideoCoverSizing.aspectRatio(storedRatio: 10, originalRatio: landscape), 4), "Custom ratio must respect the upper bound")
expect(close(VideoCoverSizing.aspectRatio(storedRatio: .nan, originalRatio: portrait), portrait), "Invalid ratio must fall back to the original")
expect(close(VideoCoverSizing.coverWidth(storedWidth: 1000, originalWidth: 184, containerWidth: 320), 272), "Oversized covers must fit narrow windows")
expect(close(VideoCoverSizing.coverWidth(storedWidth: 1000, originalWidth: 184, containerWidth: 1024), 976), "Wider windows must allow larger covers without rewriting the preference")

let windows: [CGFloat] = [80, 160, 200, 240, 320, 375, 390, 430, 600, 744, 768, 834, 1024, 1194, 1366, 1600]
let storedWidths: [Double] = [0, 1, 95, 96, 184, 320, 1000, 10000, -1, .nan, .infinity]
for window in windows {
    let range = VideoCoverSizing.widthRange(containerWidth: window)
    expect(range.lowerBound <= range.upperBound, "Slider bounds must remain valid")
    for stored in storedWidths {
        let width = VideoCoverSizing.coverWidth(storedWidth: stored, originalWidth: 184, containerWidth: window)
        expect(width.isFinite && width > 0, "Cover width must remain finite and positive")
        expect(width <= VideoCoverSizing.maximumCoverWidth(containerWidth: window), "Cover must stay inside the viewport")
        for spacing in [CGFloat(10), CGFloat(12)] {
            for requestedCount in VideoCoverSizing.gridColumnCountRange {
                let count = VideoCoverSizing.effectiveGridColumnCount(
                    storedCount: requestedCount,
                    containerWidth: window,
                    spacing: spacing
                )
                let columns = VideoCoverSizing.gridColumns(
                    columnCount: requestedCount,
                    containerWidth: window,
                    spacing: spacing
                )
                expect(columns.count == count, "Grid layout must honor the effective column count")
                expect(count >= 1 && count <= requestedCount, "Grid must clamp to at least one fitting column")

                let coverWidth = VideoCoverSizing.gridCoverWidth(
                    columnCount: requestedCount,
                    containerWidth: window,
                    spacing: spacing
                )
                expect(coverWidth.isFinite && coverWidth > 0, "Flexible cover width must remain finite and positive")
                let totalWidth = (coverWidth + VideoCoverSizing.cardHorizontalPadding) * CGFloat(count)
                    + CGFloat(count - 1) * spacing
                let availableWidth = max(1, window - VideoCoverSizing.pageHorizontalPadding)
                expect(close(totalWidth, availableWidth), "Flexible grid columns must use the full available width")
            }
        }
        for ratio in [CGFloat(0.25), CGFloat(0.5), portrait, 1, landscape, 2, 3, 3.5, 4] {
            let resize = VideoCoverSizing.imageResizeWidth(coverWidth: width, ratio: ratio, originalRatio: landscape)
            expect(resize.isFinite && resize >= 128 && resize <= 1024, "Resize requests must remain bounded")
            expect(close((resize / 64).rounded(), resize / 64), "Resize requests must reuse size buckets")
        }
    }
}

expect(
    VideoCoverSizing.imageResizeWidth(coverWidth: 0, ratio: 4, originalRatio: landscape) == 128,
    "Zero cover width must respect the minimum resize bucket"
)
expect(
    VideoCoverSizing.imageResizeWidth(coverWidth: 1, ratio: 1e-300, originalRatio: landscape) == 1024,
    "Extremely narrow ratios must respect the maximum resize bucket"
)
expect(
    VideoCoverSizing.imageResizeWidth(coverWidth: .greatestFiniteMagnitude, ratio: 0.25, originalRatio: landscape) == 1024,
    "Extreme finite cover sizes must respect the maximum resize bucket"
)
expect(
    VideoCoverSizing.imageResizeWidth(coverWidth: .infinity, ratio: 2, originalRatio: landscape) == 1024,
    "Infinite cover sizes must respect the maximum resize bucket"
)
expect(
    VideoCoverSizing.imageResizeWidth(coverWidth: 1, ratio: 1e300, originalRatio: landscape) == 128,
    "Extremely wide ratios must respect the minimum resize bucket"
)

expect(VideoCoverSizing.effectiveGridColumnCount(storedCount: 9, containerWidth: 390, spacing: 10) == 3, "Narrow phone layouts must cap columns to a usable count")
expect(VideoCoverSizing.effectiveGridColumnCount(storedCount: 9, containerWidth: 1600, spacing: 12) == 9, "Wide layouts must allow all nine selected columns")
expect(VideoCoverSizing.gridColumns(columnCount: 3, containerWidth: 1225, spacing: 12).count == 3, "Tablet grid must honor three selected columns")
expect(VideoCoverSizing.gridColumns(columnCount: 4, containerWidth: 1225, spacing: 12).count == 4, "Tablet grid must honor four selected columns")
expect(
    VideoCoverSizing.gridCoverWidth(columnCount: 4, containerWidth: 1225, spacing: 12)
        < VideoCoverSizing.gridCoverWidth(columnCount: 3, containerWidth: 1225, spacing: 12),
    "More columns must reduce each cover width while filling the same row"
)
// List preferences stay independent from the row's current rendering budget.
expect(VideoCoverSizing.listCoverWidthRange == 64...640, "List settings must allow the expanded preference range")
expect(VideoCoverSizing.normalizedPreferredListCoverWidth(1) == 64, "Preferences must retain their minimum")
expect(VideoCoverSizing.normalizedPreferredListCoverWidth(999) == 640, "Preferences must retain the 640pt maximum")
expect(VideoCoverSizing.normalizedPreferredListCoverWidth(.nan) == 96, "Invalid preferences must use the list default")
expect(VideoCoverSizing.normalizedPreferredListCoverWidth(.infinity) == 96, "Infinite preferences must use the list default")
expect(VideoCoverSizing.normalizedPreferredListCoverWidth(-1, minimumWidth: 72) == 72, "Related thumbnails must retain their own minimum")
expect(VideoCoverSizing.normalizedPreferredListCoverWidth(1, minimumWidth: -1) == 64, "Invalid minimums must not escape the slider range")
expect(VideoCoverSizing.normalizedPreferredListCoverWidth(.nan, minimumWidth: 999) == 640, "Fallback preference must remain bounded")
expect(close(VideoCoverSizing.maximumListCoverWidth(containerWidth: 1024), 640), "Wide rows must allow the full preference range")
expect(close(VideoCoverSizing.maximumListCoverWidth(containerWidth: 390, horizontalInsets: 84), 150), "First-frame budget must reserve margins and a navigation chevron")
expect(close(VideoCoverSizing.maximumListCoverWidth(containerWidth: 390, horizontalInsets: 84, trailingAccessoryWidth: 56), 94), "Active downloads must reserve the 44pt button and its second 12pt gap")
expect(close(VideoCoverSizing.maximumListCoverWidth(containerWidth: 240, horizontalInsets: 84), 1), "A narrow row must shrink below the preference minimum instead of overflowing")
expect(close(VideoCoverSizing.maximumListCoverWidth(containerWidth: 390, horizontalInsets: 84, minimumTextWidth: 288), 6), "Larger dynamic text must reduce cover width")
expect(close(VideoCoverSizing.heightLimitedListCoverWidth(640, aspectRatio: 16.0 / 9.0), 640), "Landscape related covers must fit within the row-height ceiling")
expect(close(VideoCoverSizing.maximumEffectiveListCoverWidth(containerWidth: 1024, horizontalInsets: 84), 640), "A wide list must keep the full preference ceiling")
expect(close(VideoCoverSizing.maximumEffectiveListCoverWidth(containerWidth: 390, horizontalInsets: 84), 150), "The slider ceiling must follow a narrow row budget")
expect(close(VideoCoverSizing.maximumEffectiveListCoverWidth(containerWidth: 1024, measuredRowWidth: 300, horizontalInsets: 84), 144), "Measured label width must drive the slider ceiling")
expect(close(VideoCoverSizing.maximumEffectiveListCoverWidth(containerWidth: 390, horizontalInsets: 84, trailingAccessoryWidth: 56), 94), "The slider ceiling must reserve download controls")
expect(VideoCoverSizing.boundedListCoverWidthRange(maximumWidth: 300) == 64...300, "Dynamic range must end at the available width")
expect(VideoCoverSizing.boundedListCoverWidthRange(maximumWidth: 48, minimumWidth: 72) == 48...48, "Tiny rows must produce a valid collapsed slider range")
expect(close(VideoCoverSizing.heightLimitedListCoverWidth(640, aspectRatio: 268.0 / 394.0), (268.0 / 394.0) * 360), "Portrait related covers must shrink to the row-height ceiling")
expect(close(VideoCoverSizing.heightLimitedListCoverWidth(.infinity, aspectRatio: .nan), 1), "Invalid widths must fall back to a safe positive size")
expect(close(VideoCoverSizing.effectiveListCoverWidth(storedWidth: 640, containerWidth: 1200, horizontalInsets: 84, minimumTextWidth: 144), 640), "The maximum preference must survive on a sufficiently wide row")
expect(close(VideoCoverSizing.effectiveListCoverWidth(storedWidth: 640, containerWidth: 390, horizontalInsets: 84, minimumTextWidth: 144), 150), "Narrow rows must clamp a 640pt preference to available space")
expect(close(VideoCoverSizing.effectiveListCoverWidth(storedWidth: 480, containerWidth: 1024, measuredRowWidth: 300, horizontalInsets: 84), 144), "Measured row content must replace fallback margins without subtracting them twice")
expect(close(VideoCoverSizing.effectiveListCoverWidth(storedWidth: 480, containerWidth: 390, measuredRowWidth: 1024, horizontalInsets: 84), 150), "Stale measurements wider than the new container must use fallback chrome")
expect(close(VideoCoverSizing.effectiveListCoverWidth(storedWidth: 480, containerWidth: 1024, measuredRowWidth: 300, trailingAccessoryWidth: 56), 88), "Measured download labels must still reserve their inline button")

let listPreference = 476.0
let narrowListCover = VideoCoverSizing.effectiveListCoverWidth(storedWidth: listPreference, containerWidth: 320, horizontalInsets: 84)
let wideListCover = VideoCoverSizing.effectiveListCoverWidth(storedWidth: listPreference, containerWidth: 1024, horizontalInsets: 84)
expect(close(narrowListCover, 80), "Narrow rendering must respect its remaining row budget")
expect(close(wideListCover, 476), "Returning to a wide window must recover the original preference")
expect(listPreference == 476, "Rendering must not rewrite the selected preference")

for window in [CGFloat(80), 200, 240, 320, 390, 744, 1024, 1600, .nan, .infinity, -1, 0] {
    for stored in [Double(-100), 0, 64, 96, 320, 480, 640, 10000, .nan, .infinity, -.infinity] {
        for textWidth in [CGFloat(144), 216, 288, 432] {
            let width = VideoCoverSizing.effectiveListCoverWidth(
                storedWidth: stored,
                containerWidth: window,
                horizontalInsets: 84,
                trailingAccessoryWidth: 56,
                minimumTextWidth: textWidth
            )
            expect(width.isFinite && width >= 1 && width <= 640, "All list boundaries must produce a finite bounded cover")
            expect(width <= CGFloat(VideoCoverSizing.normalizedPreferredListCoverWidth(stored)), "A row may only shrink the normalized preference")
            let safeWindow = window.isFinite && window > 0 ? window : 320
            let budget = safeWindow - 84 - 56 - textWidth - 12
            expect(width <= max(1, budget), "Image budget must preserve chrome, a button and dynamic text space")
        }
    }
}
for invalid in [CGFloat.nan, .infinity, -.infinity, -1, 0] {
    let width = VideoCoverSizing.maximumListCoverWidth(
        containerWidth: 390,
        horizontalInsets: invalid,
        trailingAccessoryWidth: invalid,
        minimumTextWidth: invalid,
        spacing: invalid
    )
    expect(close(width, 246), "Invalid chrome and spacing must sanitize to zero; text must retain its default")
    expect(close(VideoCoverSizing.effectiveListCoverWidth(storedWidth: 480, containerWidth: 390, measuredRowWidth: invalid, horizontalInsets: 84), 150), "Invalid measurements must use fallback chrome")
}
var measuredListRowWidth: CGFloat = 0
for candidate in [CGFloat.nan, .infinity, -1, 0, 500, 300, 420] {
    ListCoverRowWidthPreferenceKey.reduce(value: &measuredListRowWidth) { candidate }
}
expect(close(measuredListRowWidth, 300), "Mixed list rows must use their narrowest valid label width")

print("Cover sizing checks passed: \(checks)")
