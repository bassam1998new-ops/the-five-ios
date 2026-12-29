import CoreNetwork
import DesignSystem
import SwiftUI

/// One request: who asks for what, and the two answers, or why there are none here.
struct AccessWaitingRow: View {
    let model: AccessWaitingModel
    let request: WaitingAccessRequest
    @State private var asked: Bool?
    @Environment(\.dynamicTypeSize) private var textSize

    private var copy: AccessCopy {
        AccessCopy(language: model.context.language)
    }

    private var write: AccessWaitingModel.Write? {
        model.writes[request.id]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            summary
            if let write {
                LiveWriteNotice(write, language: copy.language) { _ in
                    Task { await model.saved(request.id) }
                }
            }
            if model.isClosedHere(request) {
                if !request.canDecideHere {
                    EmployeeNote(text: copy.text("waiting.website"))
                        .accessibilityIdentifier("access-waiting-website")
                }
            } else if write?.unconfirmedDraft == nil {
                buttons
            }
        }
        .confirmationDialog(
            question, isPresented: Binding(get: { asked != nil }, set: { if !$0 { asked = nil } }),
            titleVisibility: .visible
        ) {
            if let approve = asked {
                Button(copy.text(approve ? "waiting.approve" : "waiting.decline")) {
                    Task { await model.decide(request.id, approve: approve) }
                }
            }
            Button(copy.text("waiting.back"), role: .cancel) {}
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            FiveRecordRow(
                request.requesterName, subtitle: copy.text("waiting.wants", copy.section(request.section)),
                leading: .initials(ManagementRecordPresentation.initials(request.requesterName))
            )
            if let reason = request.reason {
                EmployeeNote(text: reason)
            }
            EmployeeNote(text: copy.day(request.createdAt))
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private var buttons: some View {
        let layout = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: CGFloat.five.space8))
            : AnyLayout(HStackLayout(spacing: CGFloat.five.space12))
        return layout { answers }
            .disabled(write?.isSending == true)
    }

    @ViewBuilder
    private var answers: some View {
        FiveButton(copy.text("waiting.approve")) { asked = true }
            .accessibilityIdentifier("access-waiting-approve")
        FiveButton(copy.text("waiting.decline"), role: .secondary) { asked = false }
            .accessibilityIdentifier("access-waiting-decline")
    }

    private var question: String {
        copy.text(asked == false ? "waiting.decline.confirm" : "waiting.approve.confirm", request.requesterName)
    }
}
