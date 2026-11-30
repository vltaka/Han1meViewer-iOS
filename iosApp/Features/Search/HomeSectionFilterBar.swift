import SwiftUI

/// The website's four quick filters, scoped to a home section. The caller
/// owns the applied state so pagination, refresh and retry use the same query.
struct HomeSectionFilterBar: View {
    let catalog: SearchOptionCatalog
    let filters: SearchFilterState
    let onApply: (SearchFilterState) -> Void

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showsTags = false

    private var columns: [GridItem] {
        let count = dynamicTypeSize.isAccessibilitySize ? 1 : (horizontalSizeClass == .regular ? 4 : 2)
        return Array(repeating: GridItem(.flexible(minimum: 0), spacing: 10), count: count)
    }

    var body: some View {
        LazyVGrid(columns: columns, spacing: 10) {
            Button {
                showsTags = true
            } label: {
                filterLabel(
                    title: "标签",
                    value: filters.tags.isEmpty
                        ? String(localized: "全部")
                        : String(format: String(localized: "search.tags.count"), filters.tags.count),
                    isActive: !filters.tags.isEmpty
                )
            }
            .buttonStyle(FilterCapsuleButtonStyle())
            .accessibilityIdentifier("homeSection.filter.tags")

            singleChoiceMenu(
                title: "排序方式", options: catalog.sortOptions,
                keyPath: \SearchFilterState.sort, defaultTitle: "默认",
                identifier: "homeSection.filter.sort"
            )
            singleChoiceMenu(
                title: "发布日期", options: catalog.releaseDates,
                keyPath: \SearchFilterState.releaseDate, defaultTitle: "全部",
                identifier: "homeSection.filter.date"
            )
            singleChoiceMenu(
                title: "时长", options: catalog.durations,
                keyPath: \SearchFilterState.duration, defaultTitle: "全部",
                identifier: "homeSection.filter.duration"
            )
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
        .sheet(isPresented: $showsTags) {
            HomeSectionTagSheet(catalog: catalog, initialFilters: filters, onApply: onApply)
        }
    }

    private func singleChoiceMenu(
        title: LocalizedStringKey,
        options: [SearchFilterOption],
        keyPath: WritableKeyPath<SearchFilterState, SearchFilterOption?>,
        defaultTitle: LocalizedStringKey,
        identifier: String
    ) -> some View {
        let selection = filters[keyPath: keyPath]
        return Menu {
            Button {
                apply(nil, at: keyPath)
            } label: {
                if selection == nil {
                    Label(defaultTitle, systemImage: "checkmark")
                } else {
                    Text(defaultTitle)
                }
            }
            ForEach(options.filter { $0.searchKey?.isEmpty == false && $0.searchKey != "全部" }) { option in
                Button {
                    apply(option, at: keyPath)
                } label: {
                    if selection?.searchKey == option.searchKey {
                        Label(option.displayName, systemImage: "checkmark")
                    } else {
                        Text(option.displayName)
                    }
                }
            }
        } label: {
            filterLabel(title: title, value: selection?.displayName, isActive: selection != nil, defaultTitle: defaultTitle)
        }
        .buttonStyle(FilterCapsuleButtonStyle())
        .accessibilityIdentifier(identifier)
    }

    private func apply(_ option: SearchFilterOption?, at keyPath: WritableKeyPath<SearchFilterState, SearchFilterOption?>) {
        var updated = filters
        updated[keyPath: keyPath] = option
        onApply(updated)
    }

    private func filterLabel(
        title: LocalizedStringKey,
        value: String?,
        isActive: Bool,
        defaultTitle: LocalizedStringKey = "全部"
    ) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.primary)
                Group {
                    if let value {
                        Text(value)
                    } else {
                        Text(defaultTitle)
                    }
                }
                .font(.caption)
                .foregroundStyle(isActive ? Color.accentColor : .secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 0)
            Image(systemName: "chevron.down")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(Color(.secondarySystemGroupedBackground), in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(isActive ? Color.accentColor : Color.secondary.opacity(0.35), lineWidth: 1)
        }
        .contentShape(Capsule())
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: isActive)
        .accessibilityElement(children: .combine)
    }
}

private struct FilterCapsuleButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

/// Tags are multi-select, so keep a local draft and issue just one search on
/// Apply. Dismissing / cancelling never mutates the active section filters.
private struct HomeSectionTagSheet: View {
    let catalog: SearchOptionCatalog
    let onApply: (SearchFilterState) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var draft: SearchFilterState

    init(catalog: SearchOptionCatalog, initialFilters: SearchFilterState, onApply: @escaping (SearchFilterState) -> Void) {
        self.catalog = catalog
        self.onApply = onApply
        _draft = State(initialValue: initialFilters)
    }

    var body: some View {
        CompatibleNavigationStack {
            List {
                Section {
                    Toggle(isOn: $draft.broad) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("模糊搜索")
                            Text("匹配包含任一已选标签的影片。关闭时更接近精确组合。")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Button("清除") {
                        draft.tags.removeAll()
                        draft.broad = false
                    }
                    .disabled(draft.tags.isEmpty && !draft.broad)
                }
                if catalog.tagSections.isEmpty {
                    Text("标签加载失败。")
                        .foregroundStyle(.secondary)
                }
                ForEach(catalog.tagSections) { section in
                    Section {
                        TagChipFlowLayout(spacing: 8, lineSpacing: 8) {
                            ForEach(section.options) { option in
                                let isSelected = draft.tags.contains(option)
                                Button {
                                    if isSelected {
                                        draft.tags.remove(option)
                                    } else {
                                        draft.tags.insert(option)
                                    }
                                } label: {
                                    HStack(spacing: 5) {
                                        Text(option.displayName)
                                            .lineLimit(1)
                                        if isSelected {
                                            Image(systemName: "checkmark")
                                                .font(.caption2.weight(.bold))
                                        }
                                    }
                                    .font(.caption)
                                    .foregroundStyle(isSelected ? Color.accentColor : Color.primary)
                                    .padding(.horizontal, 11)
                                    .padding(.vertical, 7)
                                    .background(
                                        isSelected ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.10),
                                        in: Capsule()
                                    )
                                    .overlay {
                                        Capsule()
                                            .strokeBorder(isSelected ? Color.accentColor : Color.clear, lineWidth: 1)
                                    }
                                    .contentShape(Capsule())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 6)
                    } header: {
                        Text(section.title)
                    }
                }
            }
            .navigationTitle("标签")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("应用筛选") {
                        onApply(draft)
                        dismiss()
                    }
                    .font(.headline)
                }
            }
        }
    }
}
