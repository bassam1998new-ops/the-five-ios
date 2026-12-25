import CoreNetwork
import DesignSystem
import SwiftUI

/// The photos and videos inside a correction request, or why there are none to open.
struct ProofReviewSection: View {
    let model: ProofReviewModel
    /// The request says files arrived, so finding none means they are gone.
    let wasSent: Bool
    let language: FiveAppLanguage

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: language)
    }

    var body: some View {
        Section(copy("proof.title")) {
            if model.isMissing {
                note(copy(wasSent ? "proof.gone" : "proof.none"))
                    .accessibilityIdentifier("approval-proof-missing")
            } else if let files = model.files.value {
                ForEach(files) { row($0) }
                if let problem = model.problem {
                    note(problem.message ?? LiveCopy.title(problem, language: language))
                        .accessibilityIdentifier("approval-proof-problem")
                }
            } else {
                LiveStateView(model.files, language: language, retry: { await model.load() }, content: { _ in
                    EmptyView()
                })
            }
        }
    }

    private func row(_ file: CorrectionProofFile) -> some View {
        Button {
            Task { await model.open(file) }
        } label: {
            HStack {
                Label(
                    copy.format("proof.\(file.kind.rawValue)", copy.received(file.sentAt)),
                    systemImage: file.kind == .video ? "video" : "photo"
                )
                Spacer()
                if model.openingID == file.id {
                    ProgressView()
                }
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
        }
        .disabled(model.openingID != nil)
        .accessibilityHint(copy("proof.open"))
        .accessibilityIdentifier("approval-proof-\(file.kind.rawValue)")
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
