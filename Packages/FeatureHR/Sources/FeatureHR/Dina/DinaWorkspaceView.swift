import DesignSystem
import SwiftUI

/// Native read workspace. No send, download, approval, automation or temporary-chat action is connected.
public struct DinaWorkspaceView: View {
    private let model: DinaWorkspaceModel
    private let language: FiveAppLanguage
    @State private var selection: SectionSelection?
    @FocusState private var composerFocused: Bool

    public init(model: DinaWorkspaceModel, language: FiveAppLanguage) {
        self.model = model
        self.language = language
    }

    public var body: some View {
        let current = SectionSelection(revision: model.accessRevision, section: activeSection)
        return ScreenContainer {
            VStack(spacing: CGFloat.five.space12) {
                header
                if let active = current.section {
                    if model.admittedSections.count > 1 {
                        Picker(text(.title), selection: sectionBinding(fallback: active)) {
                            ForEach(model.admittedSections, id: \.self) { item in
                                Text(sectionTitle(item))
                                    .tag(item)
                                    .accessibilityIdentifier("dina-review-section-\(item.rawValue)")
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, CGFloat.five.screenMargin)
                        .accessibilityIdentifier("dina-review-section")
                    }
                    switch active {
                    case .chat: chat
                    case .files: metadata
                    case .approvals: reviewRecords
                    }
                } else {
                    FiveEmptyState(
                        systemName: "lock",
                        title: text(model.allSectionsDenied ? .denied : .unavailable),
                        subtitle: ""
                    )
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .environment(\.locale, language.locale)
        .environment(\.layoutDirection, language.layoutDirection)
        .task(id: current) {
            composerFocused = false
            guard !Task.isCancelled, current.revision == model.accessRevision,
                  let section = current.section, section == activeSection
            else { return }
            await refresh(section)
        }
    }

    private struct SectionSelection: Hashable, Sendable {
        let revision: UUID
        let section: DinaWorkspaceModel.ReadSection?
    }

    private var activeSection: DinaWorkspaceModel.ReadSection? {
        let admitted = model.admittedSections
        guard let selection, selection.revision == model.accessRevision else { return admitted.first }
        guard let section = selection.section, admitted.contains(section) else { return admitted.first }
        return section
    }

    private func sectionBinding(fallback: DinaWorkspaceModel.ReadSection) -> Binding<DinaWorkspaceModel.ReadSection> {
        Binding(
            get: { activeSection ?? fallback },
            set: { section in
                guard model.admittedSections.contains(section) else { return }
                selection = SectionSelection(revision: model.accessRevision, section: section)
            }
        )
    }

    private func sectionTitle(_ section: DinaWorkspaceModel.ReadSection) -> String {
        switch section {
        case .chat: text(.chat)
        case .files: text(.files)
        case .approvals: text(.approvals)
        }
    }

    private var header: some View {
        HStack(spacing: CGFloat.five.space12) {
            DinaOrb(size: .tab)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(text(.title))
                    .font(Font.five.sectionTitle)
                    .accessibilityAddTraits(.isHeader)
                Text(text(model.isFixture ? .fixture : .reviewOnly))
                    .font(Font.five.hint)
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("dina-review-evidence-label")
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, CGFloat.five.screenMargin)
    }
}

private extension DinaWorkspaceView {
    var chat: some View {
        VStack(spacing: CGFloat.five.space8) {
            if case .received = model.history, model.selectedThreadID != nil {
                thread
            } else {
                history
            }

            if model.isFixture, case .received = model.history {
                composer
            }
        }
    }

    @ViewBuilder
    private var history: some View {
        switch model.history {
        case .received:
            VStack(spacing: CGFloat.five.space8) {
                TextField(
                    text(.search),
                    text: Binding(get: { model.searchText }, set: { model.setSearch($0) }),
                    prompt: Text(text(.search)).foregroundStyle(Color.five.inkSecondary)
                )
                .textFieldStyle(.roundedBorder)
                .environment(\.layoutDirection, .leftToRight)
                .multilineTextAlignment(language == .arabic ? .trailing : .leading)
                .padding(.horizontal, CGFloat.five.screenMargin)
                .accessibilityIdentifier("dina-review-history-search")

                List {
                    Text(text(.receivedHistory))
                        .font(Font.five.hint)
                        .foregroundStyle(Color.five.inkSecondary)
                    if model.visibleHistory.isEmpty {
                        Text(text(model.searchText.isEmpty ? .noHistory : .noMatch))
                            .foregroundStyle(Color.five.inkSecondary)
                    }
                    ForEach(model.visibleHistory) { entry in
                        Button {
                            Task { await model.openThread(entry.id) }
                        } label: {
                            HStack {
                                Label(title(entry.title), systemImage: "bubble.left")
                                Spacer()
                                Image(systemName: "chevron.forward")
                                    .foregroundStyle(Color.five.inkSecondary)
                                    .accessibilityHidden(true)
                            }
                            .frame(minHeight: CGFloat.five.minTapTarget)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("dina-review-history-row")
                    }
                }
                .listStyle(.plain)
                .refreshable { await model.loadHistory() }
            }
        default:
            statePanel(model.history, retry: { await model.loadHistory() })
        }
    }

    private var thread: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Button {
                composerFocused = false
                model.closeThread()
            } label: {
                Label(text(.backToHistory), systemImage: "chevron.backward")
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
            .padding(.horizontal, CGFloat.five.screenMargin)
            .accessibilityIdentifier("dina-review-thread-back")

            switch model.thread {
            case let .received(snapshot):
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: CGFloat.five.space16) {
                        Text(title(snapshot.conversation.title))
                            .font(Font.five.sectionTitle)
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityIdentifier("dina-review-thread-title")
                        Text(text(.receivedThread))
                            .font(Font.five.hint)
                            .foregroundStyle(Color.five.inkSecondary)
                        if snapshot.messages.isEmpty {
                            Text(text(.noMessages))
                                .foregroundStyle(Color.five.inkSecondary)
                        }
                        ForEach(snapshot.messages) { message in
                            DinaMessage(
                                role: message.role == .user ? .user : .assistant,
                                text: message.text
                            )
                        }
                    }
                    .padding(CGFloat.five.screenMargin)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollDismissesKeyboard(.interactively)
            default:
                statePanel(model.thread, retry: {
                    if let id = model.selectedThreadID {
                        await model.openThread(id)
                    }
                })
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            DinaComposer(
                text: Binding(get: { model.draft }, set: { model.setDraft($0) }),
                isFocused: $composerFocused,
                placeholder: text(.compose),
                addLabel: text(.attachmentUnavailable),
                micLabel: text(.voiceUnavailable),
                sendLabel: text(.sendUnavailable)
            )
            .accessibilityIdentifier("dina-review-draft-composer")
            Text(text(.localDraft))
                .font(Font.five.hint)
                .foregroundStyle(Color.five.inkSecondary)
            Text(text(.temporaryUnavailable))
                .font(Font.five.hint)
                .foregroundStyle(Color.five.inkSecondary)
        }
        .padding(.horizontal, CGFloat.five.screenMargin)
        .padding(.bottom, CGFloat.five.space8)
        .layoutPriority(1)
    }
}

private extension DinaWorkspaceView {
    @ViewBuilder
    var metadata: some View {
        switch model.artifacts {
        case let .received(entries):
            List {
                Text(text(.receivedFiles))
                    .font(Font.five.hint)
                    .foregroundStyle(Color.five.inkSecondary)
                if entries.isEmpty {
                    Text(text(.noFiles))
                }
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                        Label(title(entry.name), systemImage: "doc")
                            .font(Font.five.rowTitle)
                        if let reported = entry.reportedState, !reported.isEmpty {
                            Text(text(.sourceReported) + reported)
                                .font(Font.five.secondary)
                        }
                        Text(text(.metadataOnly))
                            .font(Font.five.hint)
                            .foregroundStyle(Color.five.inkSecondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("dina-review-metadata-row")
                }
            }
            .listStyle(.plain)
            .refreshable { await model.loadArtifacts() }
        default:
            statePanel(model.artifacts, retry: { await model.loadArtifacts() })
        }
    }

    @ViewBuilder
    private var reviewRecords: some View {
        switch model.approvals {
        case let .received(entries):
            List {
                Text(text(.receivedApprovals))
                    .font(Font.five.hint)
                    .foregroundStyle(Color.five.inkSecondary)
                if entries.isEmpty {
                    Text(text(.noApprovals))
                }
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                        Label(title(entry.title), systemImage: "checklist")
                            .font(Font.five.rowTitle)
                        if let status = entry.reportedStatus, !status.isEmpty {
                            Text(text(.sourceReported) + status)
                                .font(Font.five.secondary)
                        }
                        Text(text(.recordsOnly))
                            .font(Font.five.hint)
                            .foregroundStyle(Color.five.inkSecondary)
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("dina-review-record-row")
                }
            }
            .listStyle(.plain)
            .refreshable { await model.loadApprovalRecords() }
        default:
            statePanel(model.approvals, retry: { await model.loadApprovalRecords() })
        }
    }

    private func statePanel(
        _ state: DinaReadState<some Equatable & Sendable>,
        retry: @escaping @MainActor () async -> Void
    ) -> some View {
        VStack(spacing: CGFloat.five.space16) {
            switch state {
            case .loading:
                ProgressView(text(.loading))
            case .denied:
                FiveEmptyState(systemName: "lock", title: text(.denied), subtitle: "")
            case .unavailable, .idle:
                FiveEmptyState(systemName: "exclamationmark.circle", title: text(.unavailable), subtitle: "")
                if model.isFixture {
                    Button(text(.retry)) { Task { await retry() } }
                        .frame(minHeight: CGFloat.five.minTapTarget)
                }
            case .received:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(CGFloat.five.screenMargin)
    }

    private func title(_ value: String) -> String {
        value.isEmpty ? text(.unnamed) : value
    }

    private func text(_ label: DinaWorkspaceLabel) -> String {
        label.text(language)
    }

    private func refresh(_ section: DinaWorkspaceModel.ReadSection) async {
        switch section {
        case .chat:
            await model.loadHistory()
        case .files:
            await model.loadArtifacts()
        case .approvals:
            await model.loadApprovalRecords()
        }
    }
}
