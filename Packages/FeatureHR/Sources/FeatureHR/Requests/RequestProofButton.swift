import CoreNetwork
import DesignSystem
import SwiftUI

/// Opens the receipt or proof sent with a request, for its sender and for whoever decides it.
struct RequestProofButton: View {
    let request: ServiceRequest
    let preview: RemoteFilePreview
    let copy: WorkCopy
    let access: LiveAPI?
    let stillCurrent: (@MainActor () -> Bool)?

    init(
        request: ServiceRequest, preview: RemoteFilePreview, copy: WorkCopy,
        access: LiveAPI? = nil, stillCurrent: (@MainActor () -> Bool)? = nil
    ) {
        self.request = request
        self.preview = preview
        self.copy = copy
        self.access = access
        self.stillCurrent = stillCurrent
    }

    var body: some View {
        if request.proofName != nil {
            Button {
                Task {
                    if let access, let stillCurrent {
                        await preview.openScopedProof(
                            request.id, using: access,
                            link: { await access.serviceProofLink(preview.scope, id: request.id,
                                                                  filename: request.proofName ?? "proof") },
                            stillCurrent: stillCurrent
                        )
                    } else if case nil = access, case nil = stillCurrent {
                        await preview.openProof(of: request)
                    }
                }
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
