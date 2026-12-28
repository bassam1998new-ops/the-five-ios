import CoreNetwork
import DesignSystem
import SwiftUI

/// What was asked and what came back, so the approver can decide.
struct ApprovalExchange: View {
    let item: ApprovalItem
    let language: FiveAppLanguage

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: language)
    }

    var body: some View {
        switch item {
        case let .leave(request):
            if !request.messages.isEmpty {
                Section {
                    MessageThread(leave: request.messages, language: language)
                }
            }
        case let .correction(request):
            if let evidence = request.evidence {
                Section {
                    line("detail.question", evidence.note)
                    line("evidence.asked", kinds(evidence.proof))
                    line(
                        "evidence.received",
                        evidence.received.isEmpty ? copy("evidence.nothing") : kinds(evidence.received)
                    )
                    if let answered = evidence.answeredAt {
                        line("evidence.answeredAt", copy.received(answered))
                    }
                }
                .accessibilityIdentifier("approval-evidence")
            }
        case .details, .service, .payslipQuestion:
            EmptyView()
        }
    }

    private func kinds(_ proof: [ProofKind]) -> String {
        proof.map { copy("ask.proof.\($0.rawValue)") }.formatted(.list(type: .and).locale(language.locale))
    }

    private func line(_ key: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(copy(key))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            Text(value)
                .font(Font.five.body)
                .foregroundStyle(Color.five.ink)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
