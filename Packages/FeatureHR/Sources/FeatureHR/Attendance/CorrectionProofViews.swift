import CoreNetwork
import DesignSystem
import SwiftUI
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

/// What HR asked for, what has arrived, and the buttons that send the rest.
struct CorrectionProofView: View {
    let item: AttendanceCorrection
    let evidence: EvidenceRequest
    let model: CorrectionProofModel
    let copy: AttendanceCopy
    @State private var picking: ProofKind?
    @State private var isPicking = false

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            asked
            if item.status == .pending {
                ForEach(evidence.missing, id: \.self) { send($0) }
                progress
            }
        }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: allowedTypes) { result in
            if case let .success(url) = result, let proof = picking {
                Task { await model.choose(url, for: proof) }
            }
        }
    }

    private var asked: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(copy("question.title"))
                .font(Font.five.secondary.weight(.semibold))
            Text(evidence.note)
                .font(Font.five.secondary)
            Text(copy("proof.asked"))
                .font(Font.five.secondary.weight(.semibold))
            ForEach(evidence.proof, id: \.self) { proof in
                let arrived = evidence.received.contains(proof)
                Label(
                    "\(copy("proof.kind.\(proof.rawValue)")) · \(copy(arrived ? "proof.received" : "proof.waiting"))",
                    systemImage: arrived ? "checkmark.circle" : "circle"
                )
                .font(Font.five.secondary)
            }
        }
        .foregroundStyle(Color.five.ink)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("attendance-question")
    }

    @ViewBuilder
    private func send(_ proof: ProofKind) -> some View {
        if proof == .location, !model.canReadLocation {
            if let website = URL(string: "https://thefive.space") {
                Link(copy("question.web"), destination: website)
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
        } else {
            Button {
                if proof == .location {
                    Task { await model.sendLocation() }
                } else {
                    picking = proof
                    isPicking = true
                }
            } label: {
                Label(
                    copy("proof.send.\(proof.rawValue)"), systemImage: proof == .location ? "location" : "paperclip"
                )
                .frame(minHeight: CGFloat.five.minTapTarget)
            }
            // Without this a list row fires every button it holds.
            .buttonStyle(.borderless)
            .disabled(model.isBlocked)
            .accessibilityIdentifier("attendance-proof-\(proof.rawValue)")
        }
    }

    @ViewBuilder
    private var progress: some View {
        if model.isBusy {
            ProgressView(copy("proof.busy"))
        }
        switch model.phase {
        case .idle, .sending:
            EmptyView()
        case let .rejected(key):
            problemText(copy(key))
        case let .failed(problem):
            problemText(problem.message ?? LiveCopy.title(problem, language: copy.language))
        case .unconfirmed:
            problemText(copy("proof.unconfirmed"))
            Button(copy("proof.check")) {
                Task { await model.check() }
            }
            .buttonStyle(.borderless)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier("attendance-proof-check")
        }
        LiveWriteNotice(model.location, language: copy.language) { _ in
            Task { await model.locationConfirmed() }
        }
        .buttonStyle(.borderless)
    }

    private func problemText(_ text: String) -> some View {
        Text(text)
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.destructive)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("attendance-proof-problem")
    }

    private var allowedTypes: [UTType] {
        #if canImport(UniformTypeIdentifiers)
        (picking?.contentTypes ?? []).compactMap { UTType(mimeType: $0) }
        #else
        []
        #endif
    }
}
