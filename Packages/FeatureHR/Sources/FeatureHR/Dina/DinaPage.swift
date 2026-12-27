import CoreNetwork
import DesignSystem
import SwiftUI

enum DinaRoute: Hashable {
    case chat, memory, files, automations
}

struct DinaPage: View {
    @State private var model: DinaModel
    @State private var route: DinaRoute?
    @State private var deleting: DinaConversation?

    init(context: HRFeatureContext) {
        _model = State(initialValue: DinaModel(context: context))
    }

    private var copy: DinaCopy {
        model.copy
    }

    var body: some View {
        List {
            introduction
            actions
            chats
        }
        .searchable(text: $model.query, prompt: copy("chat.search"))
        .task { await model.load() }
        .refreshable { await model.load() }
        .onChange(of: model.isRetired) {
            if model.isRetired {
                route = nil
                deleting = nil
            }
        }
        .navigationDestination(item: $route) { route in
            destination(route)
                .environment(\.layoutDirection, copy.language.layoutDirection)
        }
        .confirmationDialog(
            copy("chat.delete.title"), isPresented: isDeleting, titleVisibility: .visible, presenting: deleting
        ) { conversation in
            Button(copy("chat.delete.confirm"), role: .destructive) {
                Task { await model.delete(conversation) }
            }
            .disabled(!model.canOpen(conversation) || model.chat.isAnswering)
            .accessibilityIdentifier("dina-delete-confirm")
            Button(copy("keep"), role: .cancel) {}
        } message: { conversation in
            Text("\(model.title(conversation))\n\(copy("chat.delete.body"))")
        }
    }

    private var isDeleting: Binding<Bool> {
        Binding(get: { deleting != nil }, set: {
            if !$0 {
                deleting = nil
            }
        })
    }

    @ViewBuilder
    private func destination(_ route: DinaRoute) -> some View {
        switch route {
        case .chat: DinaChatView(model: model.chat).navigationTitle(copy("dina"))
        case .memory: DinaMemoryPage(context: model.context).navigationTitle(copy("memory.link"))
        case .files: DinaFilesPage(context: model.context).navigationTitle(copy("files.link"))
        case .automations: AutomationsPage(context: model.context).navigationTitle(copy("automations.link"))
        }
    }

    private var introduction: some View {
        Section {
            HStack(spacing: CGFloat.five.space16) {
                DinaPortrait(.waving, size: 72)
                Text(copy("welcome"))
                    .font(Font.five.body)
                    .foregroundStyle(Color.five.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, CGFloat.five.space4)
        }
    }

    private var actions: some View {
        Section {
            row(copy("new"), symbol: "square.and.pencil", identifier: "dina-new-chat") {
                Task { await model.chat.startNew() }
                route = .chat
            }
            row(copy("memory.link"), symbol: "brain", identifier: "dina-memory-link") { route = .memory }
            row(copy("files.link"), symbol: "doc", identifier: "dina-files-link") { route = .files }
            if model.context.can(.management(.automations)) {
                row(copy("automations.link"), symbol: "bolt", identifier: "dina-automations-link") {
                    route = .automations
                }
            }
            if let limits = model.chat.limits {
                ForEach(copy.allowance(limits), id: \.self) { line in
                    Text(line)
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                        .accessibilityIdentifier("dina-allowance")
                }
            }
        }
    }

    private func row(
        _ title: String, symbol: String, identifier: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
        }
        .disabled(model.isRetired)
        .accessibilityIdentifier(identifier)
    }

    private var chats: some View {
        Section {
            if model.deletedOne {
                Label(copy("chat.deleted"), systemImage: "checkmark.circle")
                    .accessibilityIdentifier("dina-chat-deleted")
            }
            if let notice = model.archiveNotice {
                Text(notice).accessibilityIdentifier("dina-archive-notice")
            }
            if let problem = model.archiveProblem {
                Text(LiveCopy.title(problem, language: copy.language))
                    .foregroundStyle(Color.five.destructive)
            }
            if model.pendingArchive != nil {
                Text(copy("chat.archive.uncertain"))
                Button(copy("chat.archive.check")) { Task { await model.checkArchive() } }
                    .disabled(model.archiving)
                    .accessibilityIdentifier("dina-archive-check")
            }
            if model.archiving { ProgressView() }
            RecordRows(load: model.conversations, language: copy.language, retry: model.load) { all in
                if all.isEmpty {
                    FiveEmptyRow(systemName: "bubble.left.and.bubble.right", text: copy("chats.empty"))
                        .accessibilityIdentifier("dina-chats-empty")
                }
                let visible = model.visible(all)
                if !all.isEmpty && visible.isEmpty {
                    FiveEmptyRow(systemName: "magnifyingglass", text: copy("chat.filteredEmpty"))
                }
                ForEach(visible) { chat($0) }
                if all.count == 50 { Text(copy("chat.bound")).font(Font.five.secondary) }
            }
        } header: {
            Text(copy("chats"))
        }
    }

    private func chat(_ conversation: DinaConversation) -> some View {
        Button {
            guard model.canOpen(conversation) else { return }
            Task { await model.chat.open(conversation.id) }
            route = .chat
        } label: {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(model.title(conversation))
                    .font(Font.five.body)
                    .foregroundStyle(Color.five.ink)
                Text(copy.instant(conversation.updatedAt))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
        }
        .disabled(!model.canOpen(conversation))
        .swipeActions {
            if model.canOpen(conversation), !model.chat.isAnswering {
                Button(copy("chat.delete"), role: .destructive) { deleting = conversation }
                    .accessibilityIdentifier("dina-delete-chat")
            }
        }
        .accessibilityIdentifier("dina-chat-row")
    }
}
