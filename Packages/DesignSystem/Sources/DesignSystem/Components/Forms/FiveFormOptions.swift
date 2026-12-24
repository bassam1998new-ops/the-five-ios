import SwiftUI

/// The ID is independent of the visible, translated label. IDs must be unique within one picker.
public struct FiveFormOption: Identifiable, Sendable {
    public let id: String
    public let title: String
    public let subtitle: String?
    public let isEnabled: Bool

    public init(id: String, title: String, subtitle: String? = nil, isEnabled: Bool = true) {
        self.id = id
        self.title = title
        self.subtitle = subtitle
        self.isEnabled = isEnabled
    }
}

public enum FiveFormSelectionMode: Sendable {
    case single
    case multiple
}

public struct FiveFormOptionsPicker: View {
    @Environment(\.locale) private var locale
    @State private var isPresented = false
    @Binding private var selection: Set<String>
    private let title: String
    private let placeholder: String
    private let options: [FiveFormOption]
    private let mode: FiveFormSelectionMode
    private let error: String?

    public init(
        title: String,
        placeholder: String,
        options: [FiveFormOption],
        selection: Binding<Set<String>>,
        mode: FiveFormSelectionMode = .single,
        error: String? = nil
    ) {
        self.title = title
        self.placeholder = placeholder
        self.options = options
        _selection = selection
        self.mode = mode
        self.error = error
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(title)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityHidden(true)
            Button {
                isPresented = true
            } label: {
                HStack(spacing: CGFloat.five.space12) {
                    Text(summary)
                        .font(Font.five.body)
                        .foregroundStyle(selection.isEmpty ? Color.five.inkSecondary : Color.five.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    FiveSymbolImage(name: "chevron.forward")
                        .foregroundStyle(Color.five.inkSecondary)
                }
                .padding(CGFloat.five.space16)
                .frame(minHeight: CGFloat.five.rowMinHeight)
                .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.row))
                .overlay {
                    FiveRadius.continuous(FiveRadius.row)
                        .strokeBorder(error == nil ? Color.five.inkSecondary : Color.five.destructive, lineWidth: 1)
                }
            }
            .buttonStyle(FivePressStyle())
            .accessibilityLabel(title)
            .accessibilityValue(summary)
            if let error {
                FiveFormFeedback(error, kind: .validation)
            }
        }
        .sheet(isPresented: $isPresented) {
            FiveFormOptionsSheet(title: title, options: options, selection: $selection, mode: mode)
                .environment(\.locale, locale)
                .environment(\.layoutDirection, FiveTypography.isArabic(locale) ? .rightToLeft : .leftToRight)
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
            #if os(iOS)
                .presentationCornerRadius(FiveRadius.sheetTop)
            #endif
        }
    }

    private var summary: String {
        guard !selection.isEmpty else { return placeholder }
        let selected = options.filter { selection.contains($0.id) }
        guard selected.count == selection.count, selected.allSatisfy(\.isEnabled),
              mode == .multiple || selection.count <= 1
        else {
            return FiveFormOptionsCopy(locale: locale).unavailable
        }
        let separator = FiveTypography.isArabic(locale) ? "، " : ", "
        return selected.map(\.title).joined(separator: separator)
    }
}

private struct FiveFormOptionsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var draft: Set<String>
    @State private var search = ""
    @Binding private var selection: Set<String>
    private let title: String
    private let options: [FiveFormOption]
    private let mode: FiveFormSelectionMode

    init(title: String, options: [FiveFormOption], selection: Binding<Set<String>>, mode: FiveFormSelectionMode) {
        self.title = title
        self.options = options
        _selection = selection
        _draft = State(initialValue: selection.wrappedValue)
        self.mode = mode
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                searchField
                ScrollView {
                    if filtered.isEmpty {
                        FiveEmptyState(
                            systemName: "magnifyingglass",
                            title: copy.noResults,
                            subtitle: copy.trySearch
                        )
                    } else {
                        LazyVStack(spacing: 0) {
                            ForEach(filtered) { option in
                                optionRow(option)
                            }
                        }
                        .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.row))
                    }
                }
                .scrollDismissesKeyboard(.interactively)
                if !canApply {
                    FiveFormFeedback(copy.unavailable, kind: .validation)
                }
                FiveButton(copy.clear, role: .secondary, isDisabled: draft.isEmpty) {
                    draft = []
                }
                .accessibilityIdentifier("five.forms.options.clear")
            }
            .padding(CGFloat.five.space16)
            .background(Color.five.sheet)
            .navigationTitle(Text(title))
            #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
            #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(copy.cancel) { dismiss() }
                            .accessibilityIdentifier("five.forms.options.cancel")
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button(copy.apply) {
                            guard canApply else { return }
                            selection = draft
                            dismiss()
                        }
                        .disabled(!canApply)
                        .accessibilityIdentifier("five.forms.options.apply")
                    }
                }
        }
        .tint(Color.five.ink)
    }

    private var copy: FiveFormOptionsCopy {
        FiveFormOptionsCopy(locale: locale)
    }

    private var filtered: [FiveFormOption] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return options }
        return options.filter {
            $0.title.localizedStandardContains(query) || $0.subtitle?.localizedStandardContains(query) == true
        }
    }

    private var canApply: Bool {
        draft.isSubset(of: Set(options.filter(\.isEnabled).map(\.id)))
            && (mode == .multiple || draft.count <= 1)
    }

    private var searchField: some View {
        HStack(spacing: CGFloat.five.space8) {
            FiveSymbolImage(name: "magnifyingglass")
                .foregroundStyle(Color.five.inkSecondary)
            TextField(copy.search, text: $search)
                .font(Font.five.body)
                .foregroundStyle(Color.five.ink)
                .accessibilityIdentifier("five.forms.options.search")
            if !search.isEmpty {
                Button {
                    search = ""
                } label: {
                    FiveSymbolImage(name: "xmark.circle.fill")
                        .foregroundStyle(Color.five.inkSecondary)
                        .fiveMinTapTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copy.clearSearch)
            }
        }
        .padding(.horizontal, CGFloat.five.space16)
        .frame(minHeight: CGFloat.five.rowMinHeight)
        .background(Color.five.surface, in: Capsule())
        .overlay { Capsule().strokeBorder(Color.five.inkSecondary, lineWidth: 1) }
    }

    private func optionRow(_ option: FiveFormOption) -> some View {
        let isSelected = draft.contains(option.id)
        return Button {
            switch mode {
            case .single:
                draft = [option.id]
            case .multiple:
                if isSelected {
                    draft.remove(option.id)
                } else {
                    draft.insert(option.id)
                }
            }
        } label: {
            HStack(spacing: CGFloat.five.space12) {
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text(option.title)
                        .font(Font.five.rowTitle)
                    if let subtitle = option.subtitle {
                        Text(subtitle)
                            .font(Font.five.secondary)
                    }
                    if !option.isEnabled {
                        Text(copy.unavailable)
                            .font(Font.five.hint)
                    }
                }
                .foregroundStyle(option.isEnabled ? Color.five.ink : Color.five.inkSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                FiveSymbolImage(name: symbol(selected: isSelected))
                    .foregroundStyle(option.isEnabled ? Color.five.ink : Color.five.inkSecondary)
                    .fiveMinTapTarget()
            }
            .padding(.horizontal, CGFloat.five.space16)
            .padding(.vertical, CGFloat.five.space8)
            .frame(minHeight: CGFloat.five.rowMinHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!option.isEnabled)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityIdentifier("five.forms.option.\(option.id)")
    }

    private func symbol(selected: Bool) -> String {
        switch mode {
        case .single:
            selected ? "checkmark.circle.fill" : "circle"
        case .multiple:
            selected ? "checkmark.square.fill" : "square"
        }
    }
}

private struct FiveFormOptionsCopy {
    private let arabic: Bool

    init(locale: Locale) {
        arabic = FiveTypography.isArabic(locale)
    }

    var search: String {
        arabic ? "بحث" : "Search"
    }

    var clearSearch: String {
        arabic ? "مسح البحث" : "Clear search"
    }

    var noResults: String {
        arabic ? "لا توجد نتائج" : "No results"
    }

    var trySearch: String {
        arabic ? "جرّب كلمات بحث مختلفة." : "Try a different search."
    }

    var unavailable: String {
        arabic ? "غير متاح" : "Unavailable"
    }

    var cancel: String {
        arabic ? "إلغاء" : "Cancel"
    }

    var clear: String {
        arabic ? "مسح الاختيار" : "Clear selection"
    }

    var apply: String {
        arabic ? "تطبيق" : "Apply"
    }
}
