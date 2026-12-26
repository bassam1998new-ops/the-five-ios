import CoreNetwork
import DesignSystem
import SwiftUI

struct PayslipProblemSheet: View {
    @Bindable var model: PayslipProblemModel

    private var copy: PayslipsCopy {
        PayslipsCopy(language: model.context.language)
    }

    /// The draft cannot change while a send is out or waiting to be checked.
    private var isLocked: Bool {
        model.write.isSending || model.write.unconfirmedDraft != nil
    }

    var body: some View {
        NavigationStack {
            Form {
                fields.disabled(isLocked)
                Section {
                    if model.write.isSending {
                        ProgressView(copy.text("problem.sending"))
                    }
                    LiveWriteNotice(model.write, language: model.context.language) { _ in
                        Task { await model.sent() }
                    }
                }
            }
            .navigationTitle(copy.text("problem.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy.text("problem.cancel")) { model.isWriting = false }
                        .disabled(model.write.isSending)
                        .accessibilityIdentifier("payslip-problem-cancel")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy.text("problem.send")) {
                        Task { await model.send() }
                    }
                    .disabled(isLocked || model.draft == nil)
                    .accessibilityIdentifier("payslip-problem-send")
                }
            }
        }
        .environment(\.layoutDirection, model.context.language.layoutDirection)
        .interactiveDismissDisabled(model.write.isSending)
    }

    private var fields: some View {
        Section {
            Picker(copy.text("problem.category"), selection: $model.category) {
                ForEach(PayslipProblem.Category.allCases, id: \.self) {
                    Text(copy.text("problem.category.\($0.rawValue)")).tag($0)
                }
            }
            .accessibilityIdentifier("payslip-problem-category")
            TextField(copy.text("problem.message"), text: $model.message, axis: .vertical)
                .lineLimit(3 ... 8)
                .accessibilityIdentifier("payslip-problem-message")
        } footer: {
            Text(copy.count(
                model.message.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count,
                of: PayslipProblemDraft.limit
            ))
        }
    }
}
