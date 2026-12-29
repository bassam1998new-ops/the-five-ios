import CoreNetwork
import DesignSystem
import SwiftUI

struct DinaHistorySheet: View {
    @Bindable var model: DinaModel
    let newChat: () -> Void
    let open: (DinaConversation) -> Void

    @State private var deleting: DinaConversation?
    @Environment(\.dismiss) private var dismiss

    private var copy: DinaCopy { model.copy }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(action: newChat) {
                        Label(copy("new"), systemImage: "square.and.pencil")
                            .frame(minHeight: 44)
                    }
                    .disabled(model.isRetired)
                    .accessibilityIdentifier("dina-drawer-new-chat")
                    DinaSearchField(text: $model.query, prompt: copy("chat.search"))
                }
                chats
            }
            .fiveInsetGroupedListStyle()
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(copy("chats"))
            .accountInlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("chrome.close")) { dismiss() }
                        .accessibilityIdentifier("dina-history-close")
                }
            }
            .task { await model.load() }
            .refreshable { await model.load() }
            .onChange(of: model.isRetired) {
                if model.isRetired { deleting = nil }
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
    }

    private var isDeleting: Binding<Bool> {
        Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })
    }

    private var chats: some View {
        Section {
            archiveStatus
            RecordRows(load: model.conversations, language: copy.language, retry: model.load) { all in
                let visible = model.visible(all)
                if all.isEmpty {
                    FiveEmptyRow(systemName: "bubble.left.and.bubble.right", text: copy("chats.empty"))
                        .accessibilityIdentifier("dina-chats-empty")
                } else if visible.isEmpty {
                    FiveEmptyRow(systemName: "magnifyingglass", text: copy("chat.filteredEmpty"))
                }
                ForEach(visible) { chat($0) }
                if all.count == 50 { Text(copy("chat.bound")).font(.footnote) }
            }
        } footer: {
            Text(copy("chat.historyTruth"))
        }
    }

    @ViewBuilder
    private var archiveStatus: some View {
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
    }

    private func chat(_ conversation: DinaConversation) -> some View {
        Button {
            guard model.canOpen(conversation) else { return }
            open(conversation)
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.title(conversation))
                    .font(.body)
                    .foregroundStyle(Color.primary)
                Text(copy.instant(conversation.updatedAt))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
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
