import SwiftUI

/// The two entry points intentionally use separate, local display preferences.
enum VideoCoverScope {
    case home
    case homeSection
    case artist
    case tagResults

    var widthKey: String? {
        switch self {
        case .home: VideoCoverSizing.homeWidthKey
        case .homeSection: VideoCoverSizing.gridWidthKey
        case .artist: nil
        case .tagResults: nil
        }
    }

    var aspectRatioKey: String {
        switch self {
        case .home: VideoCoverSizing.homeAspectRatioKey
        case .homeSection: VideoCoverSizing.gridAspectRatioKey
        case .artist: VideoCoverSizing.artistAspectRatioKey
        case .tagResults: VideoCoverSizing.tagResultsAspectRatioKey
        }
    }

    var usesColumnCountControl: Bool {
        switch self {
        case .homeSection, .tagResults: true
        case .home, .artist: false
        }
    }

    var columnCountKey: String? {
        switch self {
        case .artist: VideoCoverSizing.artistGridColumnCountKey
        case .homeSection: VideoCoverSizing.gridColumnCountKey
        case .home: nil
        case .tagResults: VideoCoverSizing.tagResultsGridColumnCountKey
        }
    }

    var showsCoverWidth: Bool {
        if case .home = self { return true }
        return false
    }
}

/// Widths describe the cover itself; videoCardSurface adds 8pt on each side.
/// A stored zero means "use the original layout", not a zero-sized cover.
enum VideoCoverSizing {
    static let homeWidthKey = "home_video_cover_width"
    static let homeAspectRatioKey = "home_video_cover_aspect_ratio"
    static let gridWidthKey = "home_section_cover_width" // Legacy preference; no longer controls the grid.
    static let gridColumnCountKey = "home_section_grid_column_count"
    static let gridAspectRatioKey = "home_section_cover_aspect_ratio"
    static let artistAspectRatioKey = "artist_video_cover_aspect_ratio"
    static let artistGridColumnCountKey = "artist_video_grid_columns"
    static let tagResultsAspectRatioKey = "tag_results_cover_aspect_ratio"
    static let tagResultsGridColumnCountKey = "tag_results_grid_column_count"
    static let automatic: Double = 0
    static let automaticGridColumnCount = 0
    static let defaultHomeWidth: CGFloat = 184
    static let defaultArtistGridColumnCount = automaticGridColumnCount
    static let minimumGridColumnCount = 1
    static let maximumGridColumnCount = 6
    static let minimumCoverWidth: CGFloat = 96
    static let minimumGridCoverWidth: CGFloat = 72
    static let defaultGridColumnCount = 3
    static let gridColumnCountRange = 1...9
    static let coverSizeStepPercentage = 5.0
    static let aspectRatioRange: ClosedRange<Double> = 0.25...4.0
    static let cardHorizontalPadding: CGFloat = 16
    static let pageHorizontalPadding: CGFloat = 32
    static let gridSpacing: CGFloat = 12
    /// User preference range for list covers. The rendered width is separately
    /// clamped to the current row so split-view changes never rewrite this value.
    static let listCoverWidthRange: ClosedRange<Double> = 64...640
    static let defaultListCoverWidth: Double = 96
    static let relatedListMaximumCoverHeight: CGFloat = 360
    static let listRowSpacing: CGFloat = 12
    static let listMinimumTextWidth: CGFloat = 144

    static func normalizedPreferredListCoverWidth(
        _ value: Double,
        minimumWidth: CGFloat = 64
    ) -> Double {
        let minimum = min(
            listCoverWidthRange.upperBound,
            max(listCoverWidthRange.lowerBound, Double(minimumWidth.isFinite ? minimumWidth : 64))
        )
        guard value.isFinite else { return max(defaultListCoverWidth, minimum) }
        return min(listCoverWidthRange.upperBound, max(minimum, value))
    }

    /// Reserve actual row chrome, the inter-column gap, and a minimum text
    /// column before deciding how much of the row the cover may occupy.
    static func maximumListCoverWidth(
        containerWidth: CGFloat,
        horizontalInsets: CGFloat = 48,
        trailingAccessoryWidth: CGFloat = 0,
        minimumTextWidth: CGFloat = listMinimumTextWidth,
        spacing: CGFloat = listRowSpacing
    ) -> CGFloat {
        let width = containerWidth.isFinite && containerWidth > 0 ? containerWidth : 320
        let insets = horizontalInsets.isFinite && horizontalInsets > 0 ? horizontalInsets : 0
        let accessory = trailingAccessoryWidth.isFinite && trailingAccessoryWidth > 0
            ? trailingAccessoryWidth
            : 0
        let textWidth = minimumTextWidth.isFinite && minimumTextWidth > 0
            ? minimumTextWidth
            : listMinimumTextWidth
        let safeSpacing = spacing.isFinite && spacing > 0 ? spacing : 0
        let maximum = CGFloat(listCoverWidthRange.upperBound)
        // The preference minimum must not force the image over its row budget.
        // Very narrow windows and accessibility text may render below 64pt.
        let available = width - insets - accessory - textWidth - safeSpacing
        return min(maximum, max(1, available))
    }

    static func maximumEffectiveListCoverWidth(
        containerWidth: CGFloat,
        measuredRowWidth: CGFloat = 0,
        horizontalInsets: CGFloat = 48,
        trailingAccessoryWidth: CGFloat = 0,
        minimumTextWidth: CGFloat = listMinimumTextWidth,
        spacing: CGFloat = listRowSpacing
    ) -> CGFloat {
        let container = containerWidth.isFinite && containerWidth > 0 ? containerWidth : 320
        let hasMeasurement = measuredRowWidth.isFinite && measuredRowWidth > 0 && measuredRowWidth <= container
        return maximumListCoverWidth(
            containerWidth: hasMeasurement ? measuredRowWidth : container,
            horizontalInsets: hasMeasurement ? 0 : horizontalInsets,
            trailingAccessoryWidth: trailingAccessoryWidth,
            minimumTextWidth: minimumTextWidth,
            spacing: spacing
        )
    }

    static func boundedListCoverWidthRange(
        maximumWidth: CGFloat,
        minimumWidth: CGFloat = 64
    ) -> ClosedRange<Double> {
        let safeMaximum = maximumWidth.isFinite && maximumWidth > 0
            ? min(listCoverWidthRange.upperBound, Double(maximumWidth))
            : listCoverWidthRange.upperBound
        let safeMinimum = min(
            safeMaximum,
            max(listCoverWidthRange.lowerBound, minimumWidth.isFinite ? Double(minimumWidth) : listCoverWidthRange.lowerBound)
        )
        return safeMinimum...safeMaximum
    }

    /// Return the rendering width after applying the current row budget to the
    /// stored preference. The preference itself is intentionally not rewritten.
    static func effectiveListCoverWidth(
        storedWidth: Double,
        containerWidth: CGFloat,
        measuredRowWidth: CGFloat = 0,
        horizontalInsets: CGFloat = 48,
        trailingAccessoryWidth: CGFloat = 0,
        minimumTextWidth: CGFloat = listMinimumTextWidth,
        spacing: CGFloat = listRowSpacing,
        minimumWidth: CGFloat = 64
    ) -> CGFloat {
        let preferred = CGFloat(normalizedPreferredListCoverWidth(storedWidth, minimumWidth: minimumWidth))
        let maximum = maximumEffectiveListCoverWidth(
            containerWidth: containerWidth,
            measuredRowWidth: measuredRowWidth,
            horizontalInsets: horizontalInsets,
            trailingAccessoryWidth: trailingAccessoryWidth,
            minimumTextWidth: minimumTextWidth,
            spacing: spacing
        )
        return min(maximum, preferred)
    }

    /// Keep a related-video list row from becoming unreasonably tall when its
    /// cover is portrait. The stored preference remains untouched.
    static func heightLimitedListCoverWidth(
        _ width: CGFloat,
        aspectRatio: CGFloat,
        maximumHeight: CGFloat = relatedListMaximumCoverHeight
    ) -> CGFloat {
        let safeWidth = width.isFinite && width > 0 ? width : 1
        let safeRatio = aspectRatio.isFinite && aspectRatio > 0 ? aspectRatio : 16.0 / 9.0
        let safeHeight = maximumHeight.isFinite && maximumHeight > 0 ? maximumHeight : relatedListMaximumCoverHeight
        return min(safeWidth, safeRatio * safeHeight)
    }

    static func isCustomized(_ value: Double) -> Bool {
        value.isFinite && value > 0
    }

    static func maximumCoverWidth(containerWidth: CGFloat) -> CGFloat {
        guard containerWidth.isFinite else { return defaultHomeWidth }
        return max(1, containerWidth - pageHorizontalPadding - cardHorizontalPadding)
    }

    static func widthRange(containerWidth: CGFloat) -> ClosedRange<Double> {
        let maximum = maximumCoverWidth(containerWidth: containerWidth)
        return Double(min(minimumCoverWidth, maximum))...Double(maximum)
    }

    static func adjustedCoverWidth(
        currentWidth: CGFloat,
        percentageDelta: Double,
        originalWidth: CGFloat,
        containerWidth: CGFloat
    ) -> CGFloat {
        guard currentWidth.isFinite,
              originalWidth.isFinite,
              originalWidth > 0,
              percentageDelta.isFinite else {
            return currentWidth
        }

        let currentPercentage = Double(currentWidth / originalWidth) * 100
        let requestedWidth = originalWidth * CGFloat((currentPercentage + percentageDelta) / 100)
        let range = widthRange(containerWidth: containerWidth)
        return min(
            CGFloat(range.upperBound),
            max(CGFloat(range.lowerBound), requestedWidth)
        )
    }

    static func coverWidth(
        storedWidth: Double,
        originalWidth: CGFloat,
        containerWidth: CGFloat
    ) -> CGFloat {
        let maximum = maximumCoverWidth(containerWidth: containerWidth)
        // Preserve the original three-column portrait layout, even where its
        // uncustomized covers are narrower than the slider's minimum.
        guard isCustomized(storedWidth) else { return min(maximum, max(1, originalWidth)) }
        return min(maximum, max(min(minimumCoverWidth, maximum), CGFloat(storedWidth)))
    }

    static func aspectRatio(storedRatio: Double, originalRatio: CGFloat) -> CGFloat {
        guard isCustomized(storedRatio) else { return originalRatio }
        return CGFloat(min(aspectRatioRange.upperBound, max(aspectRatioRange.lowerBound, storedRatio)))
    }

    /// Keep a usable cover width on narrow phone layouts while respecting the
    /// requested column count everywhere else.
    static func effectiveGridColumnCount(
        storedCount: Int,
        containerWidth: CGFloat,
        spacing: CGFloat
    ) -> Int {
        let available = max(1, (containerWidth.isFinite ? containerWidth : defaultHomeWidth) - pageHorizontalPadding)
        let minimumCardWidth = minimumGridCoverWidth + cardHorizontalPadding
        let fittingCount = max(1, Int((available + spacing) / (minimumCardWidth + spacing)))
        let maximum = min(gridColumnCountRange.upperBound, fittingCount)
        return min(maximum, max(gridColumnCountRange.lowerBound, storedCount))
    }

    static func boundedGridColumnCount(_ count: Int) -> Int {
        min(gridColumnCountRange.upperBound, max(gridColumnCountRange.lowerBound, count))
    }

    /// Mirrors the original grid only to report its current cover width in the
    /// controls. The uncustomized view still uses its original GridItem layout.
    static func originalGridCoverWidth(containerWidth: CGFloat, phonePortrait: Bool) -> CGFloat {
        let available = max(1, containerWidth - pageHorizontalPadding)
        let spacing: CGFloat = phonePortrait ? 10 : gridSpacing
        let count = phonePortrait ? 3 : max(1, Int((available + spacing) / (160 + spacing)))
        return originalGridCoverWidth(containerWidth: containerWidth, columnCount: count, spacing: spacing)
    }

    static func originalGridCoverWidth(
        containerWidth: CGFloat,
        columnCount: Int,
        spacing: CGFloat
    ) -> CGFloat {
        let available = max(1, containerWidth - pageHorizontalPadding)
        let count = max(minimumGridColumnCount, columnCount)
        let cardWidth = (available - CGFloat(count - 1) * spacing) / CGFloat(count)
        return max(1, cardWidth - cardHorizontalPadding)
    }

    static func flexibleGridColumns(columnCount: Int, spacing: CGFloat) -> [GridItem] {
        let count = min(maximumGridColumnCount, max(minimumGridColumnCount, columnCount))
        return Array(
            repeating: GridItem(.flexible(minimum: 0), spacing: spacing, alignment: .top),
            count: count
        )
    }

    static func gridColumns(columnCount: Int, containerWidth: CGFloat, spacing: CGFloat) -> [GridItem] {
        let count = effectiveGridColumnCount(
            storedCount: columnCount,
            containerWidth: containerWidth,
            spacing: spacing
        )
        return Array(
            repeating: GridItem(.flexible(minimum: 0), spacing: spacing, alignment: .top),
            count: count
        )
    }

    /// Estimate the cover's actual width inside each evenly distributed card.
    static func gridCoverWidth(columnCount: Int, containerWidth: CGFloat, spacing: CGFloat) -> CGFloat {
        let count = effectiveGridColumnCount(
            storedCount: columnCount,
            containerWidth: containerWidth,
            spacing: spacing
        )
        let available = max(1, (containerWidth.isFinite ? containerWidth : defaultHomeWidth) - pageHorizontalPadding)
        let cardWidth = (available - CGFloat(count - 1) * spacing) / CGFloat(count)
        return max(1, cardWidth - cardHorizontalPadding)
    }

    /// Reuse a small number of resize requests while sliders move. Account for
    /// center-cropping a landscape source into a tall cover; do not multiply by
    /// screen scale here (Nuke's processor already works in points).
    static func imageResizeWidth(coverWidth: CGFloat, ratio: CGFloat, originalRatio: CGFloat) -> CGFloat {
        let required = coverWidth * max(1, originalRatio / ratio)
        return min(1024, max(128, (required / 64).rounded(.up) * 64))
    }
}

/// Measure the content proposed to list labels, after system margins and any
/// navigation accessory. Use the narrowest visible label for mixed row types.
struct ListCoverRowWidthPreferenceKey: PreferenceKey {
    static var defaultValue: CGFloat = 0

    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        let next = nextValue()
        guard next.isFinite, next > 0 else { return }
        value = value > 0 ? min(value, next) : next
    }
}

extension View {
    func measureListCoverRowWidth() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .background {
                GeometryReader { proxy in
                    Color.clear.preference(key: ListCoverRowWidthPreferenceKey.self, value: proxy.size.width)
                }
            }
    }
}

/// Consistent list-cover preference control: the selected preference is shown
/// at the leading edge, the safe preference ceiling at the trailing edge, and
/// a separate note appears only when the current layout must shrink the cover.
struct ListCoverWidthControl: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    let effectiveWidth: CGFloat
    var range: ClosedRange<Double> = VideoCoverSizing.listCoverWidthRange
    var maximumWidth: CGFloat? = nil
    var step: Double = 4

    private var controlRange: ClosedRange<Double> {
        guard let maximumWidth else { return range }
        return VideoCoverSizing.boundedListCoverWidthRange(
            maximumWidth: maximumWidth,
            minimumWidth: CGFloat(range.lowerBound)
        )
    }

    private var preferredWidth: Double {
        VideoCoverSizing.normalizedPreferredListCoverWidth(value, minimumWidth: CGFloat(range.lowerBound))
    }

    private var sliderWidth: Double {
        min(preferredWidth, controlRange.upperBound)
    }

    private var clampedWidth: CGFloat {
        min(CGFloat(preferredWidth), max(1, effectiveWidth.isFinite ? effectiveWidth : CGFloat(preferredWidth)))
    }

    private var isClampedForLayout: Bool {
        Int(clampedWidth.rounded()) < Int(preferredWidth.rounded())
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
            HStack {
                Text("当前 \(Int(sliderWidth.rounded())) pt")
                Spacer()
                Text("最大 \(Int(controlRange.upperBound.rounded())) pt")
            }
            .monospacedDigit()
            .foregroundStyle(.secondary)

            Slider(value: Binding(
                get: { sliderWidth },
                set: { value = VideoCoverSizing.normalizedPreferredListCoverWidth($0, minimumWidth: CGFloat(range.lowerBound)) }
            ), in: controlRange, step: step) {
                Text(title)
            }
            .accessibilityValue(Text("当前 \(Int(sliderWidth.rounded())) pt；最大 \(Int(controlRange.upperBound.rounded())) pt"))

            if isClampedForLayout {
                Text("当前显示 \(Int(clampedWidth.rounded())) pt（受空间限制）")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
            }
        }
    }
}
