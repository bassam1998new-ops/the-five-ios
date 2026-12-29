import CoreNetwork
import DesignSystem
import SwiftUI

struct ProfileSections: View {
    let model: AccountModel
    let context: HRFeatureContext

    private var language: FiveAppLanguage {
        context.language
    }

    var body: some View {
        if let notice = model.notice {
            Section {
                Label(copy(notice), systemImage: "checkmark.circle")
                    .foregroundStyle(Color.five.ink)
                    .accessibilityIdentifier("profile-notice")
            }
        }
        if let profile = model.linked {
            if let problem = model.profile.problem {
                Section { LiveProblemView(problem: problem, language: language) { await model.load() } }
            }
            header(profile)
            contact(profile)
            emergency(profile)
            personal(profile)
            pay(profile)
        } else if model.profile.value == .unlinked {
            unlinked
        } else {
            Section {
                LiveStateView(model.profile, language: language) { await model.load() } content: { _ in EmptyView() }
            }
        }
    }

    private var unlinked: some View {
        Section {
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                Text(copy("profile.unlinked.title"))
                    .font(Font.five.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(copy("profile.unlinked.detail"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                Text(context.organizationName)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("profile-unlinked")
        }
    }

    private func header(_ profile: AccountProfile) -> some View {
        Section {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: CGFloat.five.space12) { identity(profile) }
                VStack(alignment: .leading, spacing: CGFloat.five.space8) { identity(profile) }
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("profile-header")
            row("profile.manager", profile.managerName)
            row("profile.startDate", profile.startDate.flatMap {
                FiveLocalization.dateOnly($0, language: language)
            })
            row("profile.employeeID", profile.code.map(FiveLocalization.isolateLTR))
        }
    }

    @ViewBuilder
    private func identity(_ profile: AccountProfile) -> some View {
        FiveAvatar(initials: initials(profile.name), size: .large)
            .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(profile.name)
                .font(context.space == .employee ? Font.five.cardTitle : Font.five.headline)
                .foregroundStyle(Color.five.ink)
            let detail = [profile.position, profile.department].compactMap(\.self).joined(separator: " · ")
            if !detail.isEmpty {
                Text(detail)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
        }
    }

    private func contact(_ profile: AccountProfile) -> some View {
        Section(copy("contact.title")) {
            if context.space == .employee {
                employeePhone(profile)
            } else {
                row("contact.phone", profile.phone.map(FiveLocalization.isolateLTR) ?? copy("contact.empty"))
                editPhone(profile)
            }
            pending(.phone)
            row("contact.email", profile.email.map(FiveLocalization.isolateLTR))
        }
    }

    private func employeePhone(_ profile: AccountProfile) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: CGFloat.five.space12) {
                phoneFacts(profile)
                Spacer(minLength: CGFloat.five.space4)
                editPhone(profile).buttonStyle(.borderless)
            }
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                phoneFacts(profile)
                editPhone(profile).buttonStyle(.borderless)
            }
        }
    }

    private func phoneFacts(_ profile: AccountProfile) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(copy("contact.phone"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            Text(profile.phone.map(FiveLocalization.isolateLTR) ?? copy("contact.empty"))
                .font(Font.five.rowTitle)
                .foregroundStyle(Color.five.ink)
        }
        .accessibilityElement(children: .combine)
    }

    private func editPhone(_ profile: AccountProfile) -> some View {
        editButton(profile.phone == nil ? "contact.add" : "contact.edit", id: "profile-edit-phone") {
            model.edit(.phone)
        }
        .disabled(!model.canEdit(.phone))
    }

    private func emergency(_ profile: AccountProfile) -> some View {
        Section(copy("emergency.title")) {
            if let contact = profile.emergencyContact {
                row("emergency.name", contact.name)
                row("contact.phone", contact.phone.map(FiveLocalization.isolateLTR))
            } else {
                Text(copy("contact.empty"))
                    .foregroundStyle(Color.five.inkSecondary)
            }
            row("details.relationship", profile.emergencyRelationship)
            editButton(
                profile.emergencyContact == nil ? "contact.add" : "contact.edit", id: "profile-edit-emergency"
            ) {
                model.edit(.emergency)
            }
            .disabled(!model.canEdit(.emergency))
            pending(.emergency)
        }
    }

    private func personal(_ profile: AccountProfile) -> some View {
        let isEmpty = DetailsDraft(profile) == DetailsDraft()
        return Section(copy("details.title")) {
            row("details.preferredName", profile.preferredName)
            row("details.homeAddress", profile.homeAddress)
            if isEmpty {
                Text(copy("contact.empty"))
                    .foregroundStyle(Color.five.inkSecondary)
            }
            editButton(isEmpty ? "contact.add" : "contact.edit", id: "profile-edit-details") {
                model.edit(.details)
            }
            .disabled(!model.canEdit(.details))
            pending(.details)
        }
    }

    @ViewBuilder
    private func pay(_ profile: AccountProfile) -> some View {
        if profile.paymentMethod != nil || profile.maskedAccount != nil {
            Section(copy("pay.title")) {
                row("pay.account", profile.maskedAccount.map(FiveLocalization.isolateLTR))
                row("pay.method", profile.paymentMethod.map { AccountCopy.paymentMethod($0, language) })
            }
        }
    }

    /// A change that was not confirmed stays visible after its form is closed.
    @ViewBuilder
    private func pending(_ target: ProfileEditor) -> some View {
        let write = model.write(for: target)
        if write.unconfirmedDraft != nil {
            AccountWriteNotice(write: write, language: language, disabled: model.isBusy) {
                await model.retry(target)
            }
        }
    }

    private func editButton(_ key: String, id: String, action: @escaping () -> Void) -> some View {
        Button(copy(key), action: action)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func row(_ key: String, _ value: String?) -> some View {
        if let value {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    Text(copy(key)).foregroundStyle(Color.five.inkSecondary)
                    Spacer(minLength: CGFloat.five.space12)
                    Text(value).foregroundStyle(Color.five.ink)
                }
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text(copy(key)).foregroundStyle(Color.five.inkSecondary)
                    Text(value).foregroundStyle(Color.five.ink)
                }
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func initials(_ name: String) -> String {
        name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined()
    }

    private func copy(_ key: String) -> String {
        AccountCopy.text(key, language)
    }
}
