import CoreNetwork
import DesignSystem
import SwiftUI

/// Password reset and invitation cancelling, each only when the server offers it.
struct PersonAccessChanges: View {
    let model: PersonAccessModel
    let name: String

    private var copy: PeopleCopy {
        PeopleCopy(language: model.context.language)
    }

    private var isBusy: Bool {
        model.change.isSending || model.isInvitationSending || model.signIn.isLoading || model.signIn.problem != nil
    }

    var body: some View {
        if model.change.unconfirmedDraft == nil {
            if model.signIn.value?.canResetSignIn == true {
                PersonConfirmButton(
                    title: copy.text("access.reset"), message: copy.text("access.reset.body", name),
                    back: copy.text("confirm.back"), isDisabled: isBusy
                ) {
                    await model.perform(.resetSignIn)
                }
                .accessibilityIdentifier("person-reset-sign-in")
            }
            if model.canCancelInvitation {
                PersonConfirmButton(
                    title: copy.text("access.cancel"), message: copy.text("access.cancel.body", name),
                    back: copy.text("confirm.back"), role: .destructive, isDisabled: isBusy
                ) {
                    await model.perform(.removeAccess)
                }
                .accessibilityIdentifier("person-cancel-invitation")
            }
        }
        LiveWriteNotice(model.change, language: model.context.language) { done in
            Task { await model.confirmed(done ?? .resetSignIn) }
        }
        if let changed = model.changed {
            EmployeeNote(text: copy.text("access.done.\(changed.rawValue)"))
                .accessibilityIdentifier("person-access-done")
        }
    }
}
