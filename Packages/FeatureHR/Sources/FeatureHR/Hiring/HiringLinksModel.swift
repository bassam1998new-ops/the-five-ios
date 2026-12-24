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
    /// A lost answer is never resent: the links load again and the person looks first.
    let write = OnceWrite()

    @ObservationIgnored private let context: HRFeatureContext
    @ObservationIgnored private let api: LiveAPI
    @ObservationIgnored private let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void

    init(context: HRFeatureContext) {
        self.context = context
        api = context.api
        scope = context.scope
        report = context.report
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
        write.isLocked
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
        guard !write.isSending else { return }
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
        created = await write.run(context, reload: reload) { [api, scope] in
            await api.createHiringLink(scope, draft)
        }
        // The session was told already; only the screen is left to clear.
        if let problem = write.problem {
            await forget(problem)
        }
    }

    func edited() {
        if !write.isLocked {
            write.clear()
        }
    }

    private func tell(_ problem: APIProblem) async {
        if problem.concernsSession {
            report(problem)
        }
        await forget(problem)
    }

    private func forget(_ problem: APIProblem) async {
        guard problem.removesAccess else { return }
        created = nil
        await list.refuse(problem)
        await roles.refuse(problem)
    }
}
