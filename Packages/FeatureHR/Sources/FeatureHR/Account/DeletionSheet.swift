import CoreNetwork
import DesignSystem
import SwiftUI

struct DeletionSheet: View {
    @Bindable var model: DeletionModel
    let language: FiveAppLanguage
    let signOut: @MainActor () -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var confirms = false

    var body: some View {
        NavigationStack {
            Form {
                if model.receipt != nil {
                    finished("delete.done.title", "delete.done.body", id: "delete-done")
                } else if model.authorityRetired {
                    if model.write.isSending {
                        Section { ProgressView(copy("delete.busy")) }
                    } else {
                        finished("delete.retired.title", "delete.retired.body", id: "delete-retired-unconfirmed")
                    }
                } else if model.isProbablyDeleted {
                    finished("delete.probably.title", "delete.probably.body", id: "delete-probably")
                } else if model.isUnconfirmed {
                    unconfirmed
                } else if let state = model.state.value {
                    if let block = state.block {
                        blocked(block, workspace: state.workspace)
                    } else {
                        request(state)
                    }
                } else {
                    LiveStateView(model.state, language: language) { await model.load() } content: { _ in EmptyView() }
                }
            }
            .navigationTitle(copy("delete.title"))
            .accountInlineTitle()
            .toolbar { toolbar }
        }
        .task(id: language) { await model.load() }
        .interactiveDismissDisabled(model.isLocked)
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            if !model.isLocked {
                Button(copy("delete.keep")) {
                    model.typed = ""
                    dismiss()
                }
                .accessibilityIdentifier("delete-keep")
            } else if model.isUnconfirmed, !model.write.isSending, !model.authorityRetired {
                // Closing sends nothing; the check is still here when the screen is opened again.
                Button(copy("action.close")) { dismiss() }
                    .accessibilityIdentifier("delete-close")
            }
        }
    }

    @ViewBuilder
    private func request(_ state: AccountDeletionState) -> some View {
        if model.isStillHere {
            Section {
                Text(copy("delete.still.here"))
                    .font(Font.five.headline)
                    .accessibilityIdentifier("delete-still-here")
            }
        }
        Section {
            Text(AccountCopy.format("delete.lead", language, state.workspace))
        }
        Section(copy("delete.removes.title")) {
            ForEach(state.removes, id: \.self) { item in
                Text(AccountCopy.deletionItem("removes", item, language))
            }
        }
        Section(copy("delete.keeps.title")) {
            Text(copy("delete.keeps.lead")).font(Font.five.secondary)
            ForEach(state.keeps, id: \.self) { item in
                Text(AccountCopy.deletionItem("keeps", item, language))
            }
        }
        Section {
            TextField(copy("delete.confirm.label"), text: $model.typed)
                .fieldKeyboard(.capitals)
                .autocorrectionDisabled()
                .environment(\.layoutDirection, .leftToRight)
                .accessibilityIdentifier("delete-confirm-field")
        } header: {
            Text(copy("delete.confirm.label"))
        } footer: {
            Text(copy("delete.confirm.hint"))
        }
        submitSection
    }

    private var submitSection: some View {
        Section {
            if model.write.isSending {
                ProgressView(copy("delete.busy"))
            }
            Button(copy("delete.submit"), role: .destructive) { confirms = true }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .disabled(!model.canSubmit)
                .accessibilityIdentifier("delete-submit")
                .confirmationDialog(copy("delete.final.title"), isPresented: $confirms, titleVisibility: .visible) {
                    Button(copy("delete.submit"), role: .destructive) {
                        Task { await model.submit() }
                    }
                    .accessibilityIdentifier("delete-final-confirm")
                    Button(copy("delete.keep"), role: .cancel) {}
                } message: {
                    Text(copy("delete.final.body"))
                }
            if let problem = model.write.problem {
                Text(refusal(problem))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.destructive)
                    .accessibilityIdentifier("delete-refused")
            }
        }
    }

    private var unconfirmed: some View {
        Section {
            Text(LiveCopy.text("live.unconfirmed.title", language))
                .font(Font.five.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("delete-unconfirmed")
            Text(LiveCopy.text("live.unconfirmed.detail", language))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            if model.isChecking {
                ProgressView()
            }
            Button(LiveCopy.text("live.unconfirmed.check", language)) {
                Task { await model.check() }
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .disabled(model.isChecking)
            .accessibilityIdentifier("delete-check")
        }
    }

    private func blocked(_ block: AccountDeletionState.Block, workspace: String) -> some View {
        let key = switch block {
        case .founder: "founder"
        case .lastAdmin: "last_admin"
        case .lastMember: "last_member"
        case .unspecified: "other"
        }
        return Section {
            Text(AccountCopy.format("delete.blocked.\(key)", language, workspace))
                .accessibilityIdentifier("delete-blocked")
        }
    }

    private func finished(_ title: String, _ body: String, id: String) -> some View {
        Section {
            Text(copy(title))
                .font(Font.five.headline)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(id)
            Text(copy(body))
            Button(copy("delete.done.action")) { signOut() }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("delete-sign-out")
        }
    }

    private func refusal(_ problem: APIProblem) -> String {
        switch problem.kind {
        case .invalid: copy("delete.mismatch")
        case .tooMany: problem.message ?? copy("delete.failed")
        default: copy("delete.failed")
        }
    }

    private func copy(_ key: String) -> String {
        AccountCopy.text(key, language)
    }
}
