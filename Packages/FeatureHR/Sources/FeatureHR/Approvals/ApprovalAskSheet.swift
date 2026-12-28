import CoreNetwork
import DesignSystem
import SwiftUI

/// The question to the employee, within the server's limits. A correction also names the proof.
struct ApprovalAskSheet: View {
    let kind: ApprovalItem.Kind
    let language: FiveAppLanguage
    let confirm: (String, [ProofKind]) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var chosen: Set<ProofKind> = []

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: language)
    }

    private var proof: [ProofKind] {
        ProofKind.allCases.filter(chosen.contains)
    }

    var body: some View {
        NavigationStack {
            Form {
                field
                if kind == .attendance {
                    proofChoices
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.canvas)
            .navigationTitle(copy("ask.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("action.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy("ask.send")) {
                        confirm(text, proof)
                        dismiss()
                    }
                    .disabled(!ApprovalsModel.isReady(kind, note: text, proof: proof))
                    .accessibilityIdentifier("approval-ask-send")
                }
            }
        }
        .environment(\.layoutDirection, language.layoutDirection)
    }

    private var field: some View {
        Section {
            TextField(copy(kind == .leave ? "ask.message" : "ask.note"), text: $text, axis: .vertical)
                .lineLimit(3 ... 8)
                .accessibilityIdentifier("approval-ask-text")
        } footer: {
            Text(copy.format(
                "reject.count", copy.number(text.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count),
                copy.number(ApprovalsModel.askLength(kind).upperBound)
            ))
        }
    }

    private var proofChoices: some View {
        Section(copy("ask.proof")) {
            ForEach(ProofKind.allCases, id: \.self) { option in
                Button {
                    chosen.formSymmetricDifference([option])
                } label: {
                    HStack {
                        Text(copy("ask.proof.\(option.rawValue)"))
                            .foregroundStyle(Color.five.ink)
                        Spacer(minLength: CGFloat.five.space8)
                        if chosen.contains(option) {
                            Image(systemName: "checkmark")
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                }
                .accessibilityAddTraits(chosen.contains(option) ? .isSelected : [])
                .accessibilityIdentifier("approval-ask-\(option.rawValue)")
            }
        }
    }
}
