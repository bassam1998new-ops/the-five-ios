import CoreNetwork
import DesignSystem
import SwiftUI

/// The app sign-in of the person on the page. Nothing shows when the server will not say.
struct PersonAccessCard: View {
    let model: PersonAccessModel
    let person: PersonRecord

    private var copy: PeopleCopy {
        PeopleCopy(language: model.context.language)
    }

    var body: some View {
        if let signIn = model.signIn.value {
            FiveSurface {
                VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                    FiveSectionHeading(copy.text("access.title"))
                    FiveStatusBadge(
                        kind: badge(signIn.status), label: copy.text("access.status.\(signIn.status.rawValue)")
                    )
                    .accessibilityIdentifier("person-access-status")
                    if signIn.canInvite {
                        buttons(signIn.status)
                    }
                    if model.invitationUnconfirmed {
                        reviewInvitation
                    } else {
                        OnceWriteNotice(write: model.write, language: model.context.language)
                        outcome
                    }
                    PersonAccessChanges(model: model, name: person.name)
                }
            }
        }
    }

    private var reviewInvitation: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            note("access.invitationUnconfirmed")
            if model.signIn.problem != nil { note("access.statusUnavailable") }
            FiveButton(
                copy.text("access.checkStatus"), role: .secondary,
                isDisabled: model.isInvitationSending || model.signIn.isLoading
            ) {
                Task { await model.checkInvitationStatus() }
            }
            .accessibilityIdentifier("person-invite-check-status")
        }
        .accessibilityIdentifier("write-unconfirmed")
    }

    @ViewBuilder
    private func buttons(_ status: PersonSignIn.Status) -> some View {
        if person.email == nil {
            EmployeeNote(text: copy.text("access.noEmail"))
        } else {
            FiveButton(
                copy.text(status == .invited ? "access.resend" : "access.send"),
                isDisabled: !model.canStartInvitation
            ) {
                Task { await model.send(.email) }
            }
            .accessibilityIdentifier("person-invite-email")
            FiveButton(copy.text("access.link"), role: .secondary, isDisabled: !model.canStartInvitation) {
                Task { await model.send(.link) }
            }
            .accessibilityIdentifier("person-invite-link")
            if status == .invited {
                newLink
            }
        }
    }

    private var newLink: some View {
        PersonConfirmButton(
            title: copy.text("access.newLink"), message: copy.text("access.newLink.body"),
            back: copy.text("confirm.back"), role: .secondary, isDisabled: !model.canStartInvitation
        ) {
            await model.send(.newLink)
        }
        .accessibilityIdentifier("person-invite-new-link")
    }

    @ViewBuilder
    private var outcome: some View {
        switch model.invite {
        case nil:
            EmptyView()
        case let .link(url):
            EmployeeNote(text: copy.text("access.linkNote"))
            ShareLink(item: url) {
                Label(copy.text("access.share"), systemImage: "square.and.arrow.up")
                    .font(Font.five.button)
                    .foregroundStyle(Color.five.ink)
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
            .accessibilityIdentifier("person-invite-share")
        case .emailSent:
            note("access.sent")
        case .emailNotSent:
            note("access.notSent")
        case .emailUnknown:
            note("access.sendUnknown")
        }
    }

    private func note(_ key: String) -> some View {
        EmployeeNote(text: copy.text(key))
            .accessibilityIdentifier("person-invite-result")
    }

    private func badge(_ status: PersonSignIn.Status) -> FiveStatusKind {
        switch status {
        case .connected: .approved
        case .invited: .pending
        case .notInvited, .revoked: .draft
        }
    }
}
