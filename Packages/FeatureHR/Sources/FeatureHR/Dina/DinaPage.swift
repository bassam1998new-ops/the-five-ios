import CoreNetwork
import DesignSystem
import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

private enum DinaSheet: String, Identifiable {
    case history, more

    var id: String { rawValue }
}

/// The Dina phone workspace owns its chat, returned attachments, and menu. The HR shell's route
/// and current feature lease remain the authority; no second product switch or access gate.
struct DinaPage: View {
    @State private var model: DinaModel
    @State private var surface = DinaSurface.home
    @State private var sheet: DinaSheet?
    @State private var keyboardOpen = false
    @Environment(\.dismiss) private var dismiss

    init(context: HRFeatureContext) {
        _model = State(initialValue: DinaModel(context: context))
    }

    private var copy: DinaCopy { model.copy }

    var body: some View {
        workspace
            .environment(\.layoutDirection, copy.language.layoutDirection)
            #if os(iOS)
            .toolbar(.hidden, for: .navigationBar)
            .toolbar(.hidden, for: .tabBar)
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                keyboardOpen = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                keyboardOpen = false
            }
            #endif
            .task { await model.load() }
            .sheet(item: $sheet) { item in
                sheetContent(item)
                    .environment(\.layoutDirection, copy.language.layoutDirection)
                    .presentationDragIndicator(.visible)
                    #if os(iOS)
                    .presentationCornerRadius(36)
                    #endif
            }
            .onChange(of: model.isRetired) {
                if model.isRetired {
                    sheet = nil
                    surface = .home
                    keyboardOpen = false
                }
            }
    }

    private var workspace: some View {
        VStack(spacing: 0) {
            DinaPhoneHeader(
                copy: copy, title: currentTitle, workspace: model.isRetired ? "" : model.context.organizationName,
                enabled: !model.isRetired, back: { dismiss() }, newChat: newChat, history: openHistory
            )
            if let problem = model.retirementProblem {
                retiredNotice(problem)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if surface == .home {
                DinaChatView(model: model.chat, keyboardOpen: keyboardOpen)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                DinaFilesPage(model: model.files)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            if !model.isRetired, !(surface == .home && keyboardOpen) {
                DinaPhoneDock(copy: copy, selected: sheet == .more ? .more : surface, choose: select)
                    .disabled(model.isRetired)
            }
        }
        .background(Color.five.surface)
    }

    @ViewBuilder
    private func retiredNotice(_ problem: APIProblem) -> some View {
        if LiveCopy.canRetry(problem) {
            // This workspace lease is retired even if its refusal would normally offer Retry.
            VStack(spacing: 12) {
                Image(systemName: "lock")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(LiveCopy.title(problem, language: copy.language))
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("live-problem")
                if let detail = LiveCopy.detail(problem, language: copy.language) {
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .multilineTextAlignment(.center)
            .padding(20)
        } else {
            // The shared problem view renders these exact refusals without a retry action.
            LiveProblemView(problem: problem, language: copy.language, retry: {})
        }
    }

    private var currentTitle: String {
        if surface == .files { return copy("files.link") }
        if model.current, let active = model.conversations.value?.first(where: { $0.id == model.chat.conversationID }) {
            return model.title(active)
        }
        return copy("dina")
    }

    private func select(_ next: DinaSurface) {
        guard !model.isRetired else { return }
        if next != .files { model.files.closePreview() }
        if next == .more {
            sheet = .more
        } else {
            surface = next
        }
    }

    private func openHistory() {
        guard !model.isRetired else { return }
        model.files.closePreview()
        sheet = .history
    }

    private func newChat() {
        guard !model.isRetired else { return }
        model.files.closePreview()
        sheet = nil
        surface = .home
        Task { await model.chat.startNew() }
    }

    private func open(_ conversation: DinaConversation) {
        guard model.canOpen(conversation) else { return }
        model.files.closePreview()
        sheet = nil
        surface = .home
        Task { await model.chat.open(conversation.id) }
    }

    @ViewBuilder
    private func sheetContent(_ item: DinaSheet) -> some View {
        switch item {
        case .history: DinaHistorySheet(model: model, newChat: newChat, open: open)
        case .more: DinaMoreSheet(model: model)
        }
    }
}
