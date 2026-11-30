import SwiftUI

/// The page behind this sheet observes the same AppStorage keys, so changes
/// preview immediately. Reset affects only the entry point that opened it.
struct VideoCoverSettingsView: View {
    let scope: VideoCoverScope
    let containerWidth: CGFloat
    let originalCoverWidth: CGFloat
    let originalAspectRatio: CGFloat

    @Environment(\.dismiss) private var dismiss
    @AppStorage private var storedWidth: Double
    @AppStorage private var storedRatio: Double
    @AppStorage(VideoCoverSizing.gridColumnCountKey) private var storedColumnCount = VideoCoverSizing.defaultGridColumnCount
    @AppStorage private var storedColumns: Int
    @AppStorage private var storedTagResultsColumnCount: Int

    init(
        scope: VideoCoverScope,
        containerWidth: CGFloat,
        originalCoverWidth: CGFloat,
        originalAspectRatio: CGFloat
    ) {
        self.scope = scope
        self.containerWidth = containerWidth
        self.originalCoverWidth = originalCoverWidth
        self.originalAspectRatio = originalAspectRatio
        _storedWidth = AppStorage(
            wrappedValue: VideoCoverSizing.automatic,
            scope.widthKey ?? VideoCoverSizing.homeWidthKey
        )
        _storedRatio = AppStorage(wrappedValue: VideoCoverSizing.automatic, scope.aspectRatioKey)
        _storedColumns = AppStorage(
            wrappedValue: VideoCoverSizing.defaultArtistGridColumnCount,
            VideoCoverSizing.artistGridColumnCountKey
        )
        _storedTagResultsColumnCount = AppStorage(
            wrappedValue: VideoCoverSizing.defaultGridColumnCount,
            VideoCoverSizing.tagResultsGridColumnCountKey
        )
    }

    var body: some View {
        Form {
            if scope.showsCoverWidth {
                coverWidthSection
            }

            if scope.usesColumnCountControl {
                Section {
                    HStack {
                        Text("网格列数", tableName: "VideoCover")
                        Spacer()
                        Text("列数：\(boundedColumnCount)", tableName: "VideoCover")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                    Slider(value: columnCountBinding, in: columnCountRange, step: 1) {
                        Text("网格列数", tableName: "VideoCover")
                    } minimumValueLabel: {
                        Text(verbatim: "1")
                    } maximumValueLabel: {
                        Text(verbatim: String(VideoCoverSizing.gridColumnCountRange.upperBound))
                    }
                    .accessibilityValue(Text("列数：\(boundedColumnCount)", tableName: "VideoCover"))
                } footer: {
                    Text("每列会均分当前可用宽度；窄屏会自动限制为可容纳的列数。", tableName: "VideoCover")
                }
            }

            if case .artist = scope {
                Section {
                    Picker(selection: $storedColumns) {
                        Text("自动", tableName: "VideoCover")
                            .tag(VideoCoverSizing.automaticGridColumnCount)
                        ForEach(
                            VideoCoverSizing.minimumGridColumnCount...VideoCoverSizing.maximumGridColumnCount,
                            id: \.self
                        ) { count in
                            Text("\(count)").tag(count)
                        }
                    } label: {
                        HStack {
                            Text("每行列数", tableName: "VideoCover")
                            Spacer()
                            Text(columnCountDescription)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .pickerStyle(.menu)
                } footer: {
                    Text("作者网格的列数会按当前窗口宽度排列视频卡片。", tableName: "VideoCover")
                }
            }

            coverRatioSection

            Section {
                Button(String(localized: "恢复默认", table: "VideoCover")) {
                    switch scope {
                    case .home:
                        storedWidth = VideoCoverSizing.automatic
                    case .homeSection:
                        storedWidth = VideoCoverSizing.automatic
                        storedColumnCount = VideoCoverSizing.defaultGridColumnCount
                    case .artist:
                        storedColumns = VideoCoverSizing.automaticGridColumnCount
                    case .tagResults:
                        storedTagResultsColumnCount = VideoCoverSizing.defaultGridColumnCount
                    }
                    storedRatio = VideoCoverSizing.automatic
                }
            } footer: {
                Text("更改会自动保存；恢复默认只影响当前页面。", tableName: "VideoCover")
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("完成") { dismiss() }
            }
        }
    }

    @ViewBuilder
    private var coverWidthSection: some View {
        Section {
            HStack {
                Text("封面大小", tableName: "VideoCover")
                Spacer()
                Text(widthDescription)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            // Very narrow windows can leave only one possible width.
            // Keep its value visible without constructing a zero-span slider.
            if widthRange.lowerBound < widthRange.upperBound {
                HStack(spacing: 10) {
                    sizeStepButton(
                        systemName: "minus",
                        label: "减小封面",
                        enabled: canDecreaseCoverSize
                    ) {
                        adjustCoverSize(byPercentage: -VideoCoverSizing.coverSizeStepPercentage)
                    }

                    Slider(value: widthBinding, in: widthRange, step: 1) {
                        Text("封面大小", tableName: "VideoCover")
                    }
                    .accessibilityValue(widthDescription)

                    sizeStepButton(
                        systemName: "plus",
                        label: "增大封面",
                        enabled: canIncreaseCoverSize
                    ) {
                        adjustCoverSize(byPercentage: VideoCoverSizing.coverSizeStepPercentage)
                    }
                }
                .accessibilityElement(children: .contain)
            }

            if !VideoCoverSizing.isCustomized(storedWidth),
               originalCoverWidth < VideoCoverSizing.minimumCoverWidth {
                Text("当前默认布局的封面较小，手动调节后从 96 pt 起。", tableName: "VideoCover")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } footer: {
            Text("100% 为当前窗口下的原始大小。最小宽度 96 pt，上限随页面可用宽度调整；网格列数自动变化。", tableName: "VideoCover")
        }
    }

    private var coverRatioSection: some View {
        Section {
            HStack {
                Text("长宽比例", tableName: "VideoCover")
                Spacer()
                Text(ratioDescription)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Slider(value: ratioBinding, in: VideoCoverSizing.aspectRatioRange, step: 0.01) {
                Text("长宽比例", tableName: "VideoCover")
            } minimumValueLabel: {
                Text(verbatim: "1:4")
                    .font(.caption)
            } maximumValueLabel: {
                Text(verbatim: "4:1")
                    .font(.caption)
            }
            .accessibilityValue(ratioDescription)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ratioPreset("2:3", value: 2.0 / 3.0)
                    ratioPreset("1:1", value: 1)
                    ratioPreset("4:3", value: 4.0 / 3.0)
                    ratioPreset("16:9", value: 16.0 / 9.0)
                    ratioPreset("2:1", value: 2)
                }
            }
        } footer: {
            Text("图片保持原比例，居中裁切以填满封面；调整比例后可能裁掉部分画面边缘。", tableName: "VideoCover")
        }
    }

    private var title: Text {
        switch scope {
        case .home: Text("首页封面", tableName: "VideoCover")
        case .homeSection: Text("更多页封面", tableName: "VideoCover")
        case .artist: Text("作者视频封面", tableName: "VideoCover")
        case .tagResults: Text("标签结果封面", tableName: "VideoCover")
        }
    }

    private var widthRange: ClosedRange<Double> {
        VideoCoverSizing.widthRange(containerWidth: containerWidth)
    }

    private var columnCountRange: ClosedRange<Double> {
        Double(VideoCoverSizing.gridColumnCountRange.lowerBound)...Double(VideoCoverSizing.gridColumnCountRange.upperBound)
    }

    private var boundedColumnCount: Int {
        switch scope {
        case .tagResults:
            VideoCoverSizing.boundedGridColumnCount(storedTagResultsColumnCount)
        default:
            VideoCoverSizing.boundedGridColumnCount(storedColumnCount)
        }
    }

    private var columnCountBinding: Binding<Double> {
        Binding(
            get: { Double(boundedColumnCount) },
            set: {
                let count = VideoCoverSizing.boundedGridColumnCount(Int($0.rounded()))
                switch scope {
                case .tagResults:
                    storedTagResultsColumnCount = count
                default:
                    storedColumnCount = count
                }
            }
        )
    }

    private var effectiveWidth: CGFloat {
        VideoCoverSizing.coverWidth(
            storedWidth: storedWidth,
            originalWidth: originalCoverWidth,
            containerWidth: containerWidth
        )
    }

    private var effectiveRatio: CGFloat {
        VideoCoverSizing.aspectRatio(storedRatio: storedRatio, originalRatio: originalAspectRatio)
    }

    private var columnCountDescription: String {
        if storedColumns == VideoCoverSizing.automaticGridColumnCount {
            return String(localized: "自动", table: "VideoCover")
        }
        return "\(min(VideoCoverSizing.maximumGridColumnCount, max(VideoCoverSizing.minimumGridColumnCount, storedColumns)))"
    }

    private var widthDescription: String {
        let percent = Int((effectiveWidth / max(1, originalCoverWidth) * 100).rounded())
        return "\(percent)% · \(Int(effectiveWidth.rounded())) pt"
    }

    private var ratioDescription: String {
        String(format: "%.2f:1", Double(effectiveRatio))
    }

    private var widthBinding: Binding<Double> {
        Binding(
            get: { min(widthRange.upperBound, max(widthRange.lowerBound, Double(effectiveWidth))) },
            set: { storedWidth = min(widthRange.upperBound, max(widthRange.lowerBound, $0)) }
        )
    }

    private var canDecreaseCoverSize: Bool {
        effectiveWidth > CGFloat(widthRange.lowerBound) + 0.01
    }

    private var canIncreaseCoverSize: Bool {
        effectiveWidth < CGFloat(widthRange.upperBound) - 0.01
    }

    private func adjustCoverSize(byPercentage delta: Double) {
        let adjustedWidth = VideoCoverSizing.adjustedCoverWidth(
            currentWidth: effectiveWidth,
            percentageDelta: delta,
            originalWidth: originalCoverWidth,
            containerWidth: containerWidth
        )
        guard abs(adjustedWidth - effectiveWidth) > 0.01 else { return }
        storedWidth = Double(adjustedWidth)
    }

    private func sizeStepButton(
        systemName: String,
        label: LocalizedStringKey,
        enabled: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.body.weight(.semibold))
                .frame(width: 30, height: 30)
        }
        .buttonStyle(.bordered)
        .disabled(!enabled)
        .accessibilityLabel(Text(label, tableName: "VideoCover"))
        .accessibilityHint(Text("每次调整 5%", tableName: "VideoCover"))
    }

    private var ratioBinding: Binding<Double> {
        Binding(
            get: { Double(effectiveRatio) },
            set: { storedRatio = $0 }
        )
    }

    private func ratioPreset(_ label: String, value: Double) -> some View {
        Button { storedRatio = value } label: {
            Text(verbatim: label)
                .font(.subheadline)
                .frame(minWidth: 44, minHeight: 30)
        }
        .buttonStyle(.bordered)
        .accessibilityAddTraits(abs(Double(effectiveRatio) - value) < 0.005 ? .isSelected : [])
    }
}
