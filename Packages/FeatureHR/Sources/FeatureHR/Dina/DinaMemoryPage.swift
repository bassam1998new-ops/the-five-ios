import CoreNetwork
import DesignSystem
import SwiftUI

private enum MemoryReview: Identifiable {
    case add(String)
    case forget(DinaMemory)

    var id: String {
        switch self {
        case .add: "add"
        case let .forget(memory): memory.id.uuidString
        }
    }

    var text: String {
        switch self {
        case let .add(text): text
        case let .forget(memory): memory.text
        }
    }
}

struct DinaMemoryPage: View {
    @State private var model: DinaMemoryModel
    @State private var review: MemoryReview?
    @Environment(\.dynamicTypeSize) private var typeSize

    init(context: HRFeatureContext) {
        _model = State(initialValue: DinaMemoryModel(context: context))
    }

    private var copy: DinaCopy {
        model.copy
    }

    var body: some View {
        List {
            scopePicker
            if model.selection != .company {
                addition
            }
            memories
        }
        .fiveInsetGroupedListStyle()
        .searchable(text: $model.query, prompt: copy("memory.search"))
        .scrollDismissesKeyboard(.interactively)
        .task { await model.load() }
        .refreshable { await model.load() }
        .sheet(item: $review) { value in
            reviewSheet(value)
        }
        .onChange(of: model.isRetired) {
            if model.isRetired {
                review = nil
            }
        }
    }

    private var scopePicker: some View {
        Section {
            Picker(copy("memory.scope"), selection: Binding(
                get: { model.selection }, set: { next in Task { await model.select(next) } }
            )) {
                ForEach(DinaMemoryScope.allCases, id: \.self) { scope in
                    Text(copy("memory.scope.\(scope.rawValue)")).tag(scope)
                }
            }
            .pickerStyle(.menu)
            .disabled(!model.canSelect)
            .accessibilityIdentifier("dina-memory-scope")
        } footer: {
            if model.selection == .company {
                Text(copy("memory.company.note"))
            }
        }
    }

    private var addition: some View {
        Section {
            TextField(copy("memory.placeholder"), text: $model.draft, axis: .vertical)
                .lineLimit(1 ... 6)
                .disabled(!model.current || !model.canSelect)
                .accessibilityLabel(copy("memory.new"))
                .accessibilityIdentifier("dina-memory-input")
            if model.text.utf16.count > DinaMemoryModel.limit {
                Text(copy("memory.tooLong"))
                    .foregroundStyle(Color.five.destructive)
                    .font(Font.five.secondary)
                    .accessibilityIdentifier("dina-memory-too-long")
            }
            Button {
                review = .add(model.text)
            } label: {
                Label(copy("memory.add"), systemImage: "plus")
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
            .disabled(!model.canAdd)
            .accessibilityIdentifier("dina-memory-add")
            LiveWriteNotice(model.addition, language: copy.language) { _ in }
        } footer: {
            Text(copy("memory.lead"))
        }
    }

    private var memories: some View {
        Section {
            if let notice = model.notice {
                Text(notice)
                    .accessibilityIdentifier("dina-memory-notice")
            }
            if let removalProblem = model.removalProblem {
                Text(removalProblem.message ?? LiveCopy.title(removalProblem, language: copy.language))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.destructive)
                    .accessibilityIdentifier("dina-memory-forget-problem")
            }
            if model.pendingRemoval != nil {
                Text(copy("memory.forget.uncertain"))
                    .accessibilityIdentifier("dina-memory-forget-uncertain")
                Button(copy("memory.forget.check")) { Task { await model.checkRemoval() } }
                    .disabled(model.busy)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("dina-memory-forget-check")
            }
            if model.busy {
                ProgressView()
            }
            RecordRows(load: model.memories, language: copy.language, retry: model.load) { all in
                if let problem = model.memories.problem, LiveCopy.canRetry(problem) {
                    Button(LiveCopy.retry(copy.language)) { Task { await model.load() } }
                        .accessibilityIdentifier("live-retry")
                }
                let visible = model.visible(all)
                if all.isEmpty {
                    FiveEmptyRow(systemName: "brain", text: copy("memory.empty"))
                        .accessibilityIdentifier("dina-memory-empty")
                } else if visible.isEmpty {
                    FiveEmptyRow(systemName: "magnifyingglass", text: copy("memory.filteredEmpty"))
                        .accessibilityIdentifier("dina-memory-filtered-empty")
                }
                ForEach(visible) { row($0) }
            }
        }
    }

    private func row(_ memory: DinaMemory) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(memory.text)
                .accessibilityIdentifier("dina-memory-row")
                .font(Font.five.body)
                .foregroundStyle(Color.five.ink)
            Text("\(copy.kind(memory.kind)) · \(copy(memory.owner == .company ? "memory.company" : "memory.personal"))")
            Text(copy.filled("memory.expires", copy.instant(memory.expiresAt)))
            if memory.owner == .company {
                Text(copy("memory.company.note"))
            } else if model.canForget(memory) {
                Button(copy("memory.forget"), role: .destructive) { review = .forget(memory) }
                    .buttonStyle(.borderless)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("dina-memory-forget")
            }
        }
        .font(Font.five.secondary)
        .foregroundStyle(Color.five.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// A readable full-text review, including long and mixed-direction personal instructions.
    private func reviewSheet(_ value: MemoryReview) -> some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: CGFloat.five.space16) {
                    Text(copy("memory.personal"))
                        .font(Font.five.headline)
                    Text(value.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("dina-memory-reviewed-text")
                    if case .forget = value {
                        Text(copy("memory.forget.body"))
                    }
                    reviewActions(value)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(CGFloat.five.space16)
            }
            .navigationTitle(reviewTitle(value))
            .accountInlineTitle()
        }
        .environment(\.layoutDirection, copy.language.layoutDirection)
    }

    private func reviewTitle(_ value: MemoryReview) -> String {
        switch value {
        case .add: copy("memory.add.title")
        case .forget: copy("memory.forget.title")
        }
    }

    @ViewBuilder
    private func reviewActions(_ value: MemoryReview) -> some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 8) {
                cancelReview
                confirm(value)
            }
        } else {
            HStack(spacing: 8) {
                cancelReview
                confirm(value)
            }
        }
    }

    private var cancelReview: some View {
        Button { review = nil } label: {
            Text(copy("cancel"))
                .frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
    }

    @ViewBuilder
    private func confirm(_ value: MemoryReview) -> some View {
        switch value {
        case let .add(text):
            Button {
                review = nil
                Task { await model.add(text) }
            } label: {
                Text(copy("memory.add")).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.five.primaryAction)
            .disabled(!model.canAdd || model.text != text)
            .accessibilityIdentifier("dina-memory-add-confirm")
        case let .forget(memory):
            Button(role: .destructive) {
                review = nil
                Task { await model.forget(memory) }
            } label: {
                Text(copy("memory.forget")).frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.five.destructive)
            .disabled(!model.canForget(memory))
            .accessibilityIdentifier("dina-memory-forget-confirm")
        }
    }
}
