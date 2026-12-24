import CoreAuth
import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class HiringLinksModel {
    /// The channel names the server stores.
    static let channels = ["Careers page", "LinkedIn", "Facebook", "WhatsApp", "Referral", "Other"]

    let list = LiveLoad<HiringLinkList>()
    let roles = LiveLoad<HiringRoleList>()
    var query = ""
    private(set) var created: HiringLink?

    /// The new link being filled in. Kept while its save is not confirmed.
    var roleID: UUID?
    var label = ""
    var labelArabic = ""
    var channel = HiringLinksModel.channels[0]
    var isDefault = false
    private(set) var showsErrors = false
    private(set) var write: SafeWrite<HiringLinkDraft, HiringLink>

    @ObservationIgnored private let api: LiveAPI
    @ObservationIgnored private let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void

    init(context: HRFeatureContext) {
        let api = context.api
        let scope = context.scope
        self.api = api
        self.scope = scope
        report = context.report
        write = SafeWrite { draft, key in await api.createHiringLink(scope, key: key, draft) }
    }

    var rows: [HiringLink] {
        let text = HiringInput.clean(query)
        return (list.value?.links ?? []).filter { link in
            !link.isArchived && (text.isEmpty || [link.label, link.labelArabic, roleTitle(link.roleID) ?? ""]
                .contains { $0.localizedStandardContains(text) })
        }
    }

    /// Roles a link can point to.
    var linkableRoles: [HiringRole] {
        (roles.value?.roles ?? []).filter { $0.status == .open }
    }

    func roleTitle(_ id: UUID) -> String? {
        roles.value?.roles.first { $0.id == id }?.title
    }

    var isLocked: Bool {
        write.isSending || write.unconfirmedDraft != nil
    }

    func reload() async {
        if let problem = await list.load({ [api, scope] in await api.hiringLinks(scope) }) {
            await tell(problem)
        }
        if list.value != nil {
            await roles.load { [api, scope] in await api.hiringRoles(scope) }
        }
    }

    func startNew() {
        created = nil
        guard !isLocked else { return }
        write.clear()
        roleID = linkableRoles.first?.id
        label = ""
        labelArabic = ""
        channel = Self.channels[0]
        isDefault = false
        showsErrors = false
    }

    var errors: [String: String] {
        var errors: [String: String] = [:]
        if roleID == nil {
            errors["role"] = "link.error.role"
        }
        if HiringInput.clean(label).isEmpty {
            errors["label"] = "link.error.label"
        }
        if label.count > 160 {
            errors["label"] = "form.error.tooLong"
        }
        if labelArabic.count > 160 {
            errors["labelArabic"] = "form.error.tooLong"
        }
        return errors
    }

    func error(_ field: String) -> String? {
        showsErrors ? errors[field] : nil
    }

    func save() async {
        showsErrors = true
        guard errors.isEmpty, !isLocked, let roleID else { return }
        let draft = HiringLinkDraft(
            roleID: roleID, label: HiringInput.clean(label),
            labelArabic: HiringInput.clean(labelArabic).nilIfEmpty, channel: channel, isDefault: isDefault
        )
        if let link = await write.send(draft) {
            await finish(link)
        } else if let problem = write.problem {
            await tell(problem)
        }
    }

    func finish(_ link: HiringLink) async {
        created = link
        await reload()
    }

    func edited() {
        if case .refused = write.phase {
            write.clear()
        }
    }

    private func tell(_ problem: APIProblem) async {
        if problem.concernsSession {
            report(problem)
        }
        guard problem.removesAccess else { return }
        write.retire()
        created = nil
        await list.refuse(problem)
        await roles.refuse(problem)
    }
}
