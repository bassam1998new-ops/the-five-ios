#if DEBUG
import SwiftUI

/// The coordinator owns the draft. This view edits only the supplied bindings.
public struct TakeoverLeaveRequestScreen: View {
    private enum EditingAnchor: Hashable {
        case note
        case footer
    }

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Binding private var typeID: String?
    @Binding private var range: FiveFormDateRange
    @Binding private var note: String
    @FocusState private var noteFocused: Bool
    @State private var previousViewportHeight: CGFloat?
    private let appearance: ColorScheme
    private let arabic: Bool
    private let showsCancel: Bool
    private let onReview: () -> Void
    private let onCancel: () -> Void

    public init(
        appearance: ColorScheme = .light,
        arabic: Bool,
        typeID: Binding<String?>,
        range: Binding<FiveFormDateRange>,
        note: Binding<String>,
        showsCancel: Bool = false,
        onReview: @escaping () -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.appearance = appearance
        self.arabic = arabic
        _typeID = typeID
        _range = range
        _note = note
        self.showsCancel = showsCancel
        self.onReview = onReview
        self.onCancel = onCancel
    }

    public var body: some View {
        ScreenContainer {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: CGFloat.five.space24) {
                        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                            TakeoverFormsHeader(
                                title: copy.formHeading,
                                step: copy.requestStep,
                                symbol: "calendar.badge.plus"
                            )
                            TakeoverFormsNotice(text: copy.previewNotice)
                        }
                        requestFields
                        // Keep the CTA in the same scrollable content while typing.
                        // A second pinned bar above the native keyboard toolbar hides the note.
                        if noteFocused {
                            requestCTA(embedded: true)
                                .id(EditingAnchor.footer)
                        }
                    }
                    .frame(maxWidth: CGFloat.five.iPadContentMaxWidth, alignment: .leading)
                    .padding(.horizontal, CGFloat.five.screenMargin)
                    .padding(.vertical, CGFloat.five.space20)
                    .frame(maxWidth: .infinity)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: noteFocused) { _, focused in
                    if focused {
                        revealEditor(using: proxy)
                    }
                }
                .onGeometryChange(for: CGFloat.self) { geometry in
                    max(0, geometry.size.height - geometry.safeAreaInsets.top - geometry.safeAreaInsets.bottom)
                } action: { height in
                    // Only a shrinking viewport (e.g. a keyboard opening) needs realignment.
                    // Typing, scrolling by hand, and keyboard dismissal do not reposition the form.
                    let previous = previousViewportHeight
                    previousViewportHeight = height
                    if noteFocused, let previous, height + 1 < previous {
                        revealEditor(using: proxy)
                    }
                }
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if !noteFocused {
                        requestCTA(embedded: false)
                    }
                }
            }
        }
        .navigationTitle(Text(copy.title))
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.five.canvas, for: .navigationBar)
            .toolbarBackground(noteFocused ? .visible : .automatic, for: .navigationBar)
        #endif
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(copy.title)
                        .font(Font.five.headline)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("journey-request")
                }
                if showsCancel {
                    ToolbarItem(placement: .primaryAction) {
                        Button(copy.cancel) {
                            noteFocused = false
                            onCancel()
                        }
                        .accessibilityIdentifier("journey-request-cancel")
                    }
                }
            }
            .environment(\.locale, copy.locale)
            .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
            .preferredColorScheme(appearance)
            .tint(Color.five.ink)
            .onChange(of: typeID) { _, _ in noteFocused = false }
    }

    private func revealEditor(using proxy: ScrollViewProxy) {
        // On accessibility-sized text, prioritize the entire editor rather than fitting both the
        // editor and the review action into a small keyboard viewport. The CTA remains scrollable.
        proxy.scrollTo(dynamicTypeSize.isAccessibilitySize ? EditingAnchor.note : .footer, anchor: .bottom)
    }

    private func requestCTA(embedded: Bool) -> some View {
        TakeoverFormsCTA(
            title: copy.review,
            isDisabled: !canReview,
            identifier: "journey-request-review",
            hint: reviewBlocker,
            embedded: embedded
        ) {
            guard canReview else { return }
            noteFocused = false
            onReview()
        }
    }

    private var copy: TakeoverFormsCopy {
        TakeoverFormsCopy(arabic: arabic)
    }

    private var hasAvailableType: Bool {
        copy.leaveOptions.contains { $0.id == typeID && $0.isEnabled }
    }

    private var canReview: Bool {
        hasAvailableType && range.isChronological
    }

    private var reviewBlocker: String? {
        if !hasAvailableType {
            return copy.chooseTypeToContinue
        }
        return range.isChronological ? nil : copy.correctDatesToContinue
    }

    private var requestFields: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space20) {
            FiveFormTypeMenu(
                title: copy.leaveType,
                placeholder: copy.chooseType,
                options: copy.leaveOptions,
                selection: $typeID,
                error: typeID != nil && !hasAvailableType ? copy.typeError : nil,
                identifier: "journey-request-type"
            )
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                Text(copy.dates)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityAddTraits(.isHeader)
                FiveFormDateRangeSelector(
                    range: $range,
                    startLabel: copy.start,
                    endLabel: copy.end,
                    error: !range.isChronological ? copy.dateError : nil,
                    accessibilityPrefix: "journey-request",
                    onBeginEditing: { noteFocused = false }
                )
            }
            FiveFormNoteField(
                label: copy.note,
                text: $note,
                hint: copy.optionalHint,
                identifier: "journey-request-note",
                focus: $noteFocused
            )
            .id(EditingAnchor.note)
            Text(copy.reviewHint)
                .font(Font.five.hint)
                .foregroundStyle(Color.five.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// Shows the coordinator's exact draft. Only the coordinator can save a sample and show its receipt.
public struct TakeoverLeaveReviewScreen: View {
    private let appearance: ColorScheme
    private let arabic: Bool
    private let typeID: String
    private let range: FiveFormDateRange
    private let note: String
    private let allowsSubmit: Bool
    private let onSubmit: () -> Void
    private let onEdit: () -> Void

    public init(
        appearance: ColorScheme = .light,
        arabic: Bool,
        typeID: String,
        range: FiveFormDateRange,
        note: String,
        allowsSubmit: Bool = true,
        onSubmit: @escaping () -> Void,
        onEdit: @escaping () -> Void
    ) {
        self.appearance = appearance
        self.arabic = arabic
        self.typeID = typeID
        self.range = range
        self.note = note
        self.allowsSubmit = allowsSubmit
        self.onSubmit = onSubmit
        self.onEdit = onEdit
    }

    public var body: some View {
        ScreenContainer {
            ScrollView {
                VStack(alignment: .leading, spacing: CGFloat.five.space20) {
                    VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                        TakeoverFormsHeader(
                            title: copy.reviewHeading,
                            step: copy.reviewStep,
                            symbol: "doc.text.magnifyingglass"
                        )
                        TakeoverFormsNotice(text: copy.previewNotice)
                    }
                    summary
                    FiveFormFeedback(copy.reviewNotice)
                    if !valid {
                        FiveFormFeedback(copy.reviewError, kind: .validation)
                    }
                    if !allowsSubmit {
                        FiveFormFeedback(copy.standaloneNotice)
                    }
                }
                .frame(maxWidth: CGFloat.five.iPadContentMaxWidth, alignment: .leading)
                .padding(.horizontal, CGFloat.five.screenMargin)
                .padding(.vertical, CGFloat.five.space20)
                .frame(maxWidth: .infinity)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if allowsSubmit {
                    TakeoverFormsCTA(
                        title: copy.saveSample,
                        isDisabled: !valid,
                        identifier: "journey-review-submit",
                        hint: valid ? nil : copy.reviewError,
                        embedded: false
                    ) {
                        guard valid else { return }
                        onSubmit()
                    }
                }
            }
        }
        .navigationTitle(Text(copy.review))
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(copy.review)
                        .font(Font.five.headline)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("journey-review")
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(copy.edit, action: onEdit)
                        .accessibilityIdentifier("journey-review-edit")
                }
            }
            .environment(\.locale, copy.locale)
            .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
            .preferredColorScheme(appearance)
            .tint(Color.five.ink)
    }

    private var copy: TakeoverFormsCopy {
        TakeoverFormsCopy(arabic: arabic)
    }

    private var selectedType: FiveFormOption? {
        copy.leaveOptions.first { $0.id == typeID && $0.isEnabled }
    }

    private var valid: Bool {
        selectedType != nil && range.isChronological
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 0) {
            reviewRow(copy.leaveType, value: selectedType?.title ?? copy.chooseType)
            Divider().overlay(Color.five.hairline)
            reviewRow(copy.start, value: FiveFormDateRange.display(range.start, locale: copy.locale))
            Divider().overlay(Color.five.hairline)
            reviewRow(copy.end, value: FiveFormDateRange.display(range.end, locale: copy.locale))
            Divider().overlay(Color.five.hairline)
            reviewRow(
                copy.note,
                value: note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? copy.noNote : note
            )
        }
        .padding(.horizontal, CGFloat.five.space16)
        .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.card))
    }

    private func reviewRow(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(label)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            Text(value)
                .font(Font.five.rowTitle)
                .foregroundStyle(Color.five.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, CGFloat.five.space12)
        .accessibilityElement(children: .combine)
    }
}

private struct TakeoverFormsHeader: View {
    let title: String
    let step: String
    let symbol: String

    var body: some View {
        HStack(alignment: .center, spacing: CGFloat.five.space12) {
            FiveSymbolImage(name: symbol)
                .font(Font.five.title2)
                .foregroundStyle(Color.five.moduleAccentLeave)
                .frame(width: 48, height: 48)
                .background(Color.five.grouped, in: FiveRadius.continuous(FiveRadius.row))
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(step)
                    .font(Font.five.hint)
                    .foregroundStyle(Color.five.inkSecondary)
                Text(title)
                    .font(Font.five.sectionTitle)
                    .foregroundStyle(Color.five.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
    }
}

private struct TakeoverFormsNotice: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: CGFloat.five.space8) {
            FiveSymbolImage(name: "info.circle")
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(Font.five.hint)
        .foregroundStyle(Color.five.inkSecondary)
        .accessibilityElement(children: .combine)
    }
}

private struct TakeoverFormsCTA: View {
    let title: String
    let isDisabled: Bool
    let identifier: String
    let hint: String?
    let embedded: Bool
    let action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if !embedded {
                Divider().overlay(Color.five.hairline)
            }
            if let hint {
                Text(hint)
                    .font(Font.five.hint)
                    .foregroundStyle(Color.five.inkSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, embedded ? 0 : CGFloat.five.screenMargin)
                    .padding(.top, CGFloat.five.space8)
            }
            FiveButton(title, isDisabled: isDisabled, action: action)
                .accessibilityIdentifier(identifier)
                .frame(maxWidth: CGFloat.five.iPadContentMaxWidth)
                .padding(.horizontal, embedded ? 0 : CGFloat.five.screenMargin)
                .padding(.vertical, CGFloat.five.space8)
                .frame(maxWidth: .infinity)
        }
        .background(Color.five.canvas)
    }
}
#endif
