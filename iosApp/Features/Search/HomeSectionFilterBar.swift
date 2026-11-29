import SwiftUI

/// The website's four quick filters, scoped to a home section. The caller
/// owns the applied state so pagination, refresh and retry use the same query.
struct HomeSectionFilterBar: View {
    let catalog: SearchOptionCatalog
    let filters: SearchFilterState
    let onApply: (SearchFilterState) -> Void

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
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
            .buttonStyle(.plain)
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
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 8))
        .overlay {
            RoundedRectangle(cornerRadius: 8)
                .strokeBorder(isActive ? Color.accentColor : Color.secondary.opacity(0.35), lineWidth: 1)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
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
                        ForEach(section.options) { option in
                            Button {
                                if draft.tags.contains(option) {
                                    draft.tags.remove(option)
                                } else {
                                    draft.tags.insert(option)
                                }
                            } label: {
                                HStack {
                                    Text(option.displayName)
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if draft.tags.contains(option) {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                                .contentShape(Rectangle())
                            }
                            .accessibilityAddTraits(draft.tags.contains(option) ? .isSelected : [])
                        }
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
