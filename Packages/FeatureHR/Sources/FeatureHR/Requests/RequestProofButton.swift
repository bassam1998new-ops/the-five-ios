import CoreNetwork
import DesignSystem
import SwiftUI

/// Opens the receipt or proof sent with a request, for its sender and for whoever decides it.
struct RequestProofButton: View {
    let request: ServiceRequest
    let preview: RemoteFilePreview
    let copy: WorkCopy

    var body: some View {
        if request.proofName != nil {
            Button {
                Task { await preview.openProof(of: request) }
            } label: {
                Label(copy("proof.open"), systemImage: "doc.text.magnifyingglass")
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
            .buttonStyle(.borderless)
            .disabled(preview.openingID != nil)
            .accessibilityIdentifier("request-proof-open")
            if preview.openingID == request.id {
                ProgressView()
            }
            if preview.failedID == request.id, let problem = preview.problem {
                Text(problem.message ?? LiveCopy.title(problem, language: copy.language))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.destructive)
                    .accessibilityIdentifier("request-proof-problem")
            }
        }
    }
}

extension RemoteFilePreview {
    func openProof(of request: ServiceRequest) async {
        await open(request.id) { [api, scope] in
            await api.serviceProofLink(scope, id: request.id, filename: request.proofName ?? "proof")
        }
    }
}
