import CoreAuth
import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class HiringLinksModel {
    /// The channel names the server stores.
    static let channels = ["Careers page", "LinkedIn", "Facebook", "WhatsApp", "Referral", "Other"]

    struct Question: HiringQuestion {
        let role: UUID?
        let status: String?
        var search: String { "" }
    }

    let pages: HiringPages<Question, HiringLinkList>
    let rolePages = HiringPages<HiringNoQuestion, HiringRoleList>()
    var query = ""
    var filterRole: UUID?
    var filterStatus: String?

    var question: Question { Question(role: filterRole, status: filterStatus) }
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

    init(context: HRFeatureContext, pageSize: Int = 50) {
        pages = HiringPages(pageSize: pageSize)
        self.context = context
        api = context.currentWorkAPI
        scope = context.scope
        report = context.report
        _ = context.onRetirement { [weak self] in self?.retire() }
    }

    private func retire() {
        pages.retire(APIProblem(.denied))
        rolePages.retire(APIProblem(.denied))
        created = nil
        roleID = nil
        label = ""
        labelArabic = ""
        filterRole = nil
        write.retireReviewed()
    }

    var list: LiveLoad<HiringLinkList> {
        pages.load
    }

    var roles: LiveLoad<HiringRoleList> {
        rolePages.load
    }

    var rows: [HiringLink] {
        let text = HiringInput.clean(query)
        return (list.value?.links ?? []).filter { link in
            (filterStatus != nil || !link.isArchived) && (text.isEmpty || [
                link.label,
                link.labelArabic,
                roleTitle(link.roleID) ?? "",
            ]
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
        if let problem = await pages.reload(question, read: read) {
            await tell(problem)
        }
        if list.value != nil {
            let all = HiringPages<HiringNoQuestion, HiringRoleList>.everything
            _ = await rolePages.reload(HiringNoQuestion(), atLeast: all) { [api, scope] in
                await api.hiringRoles(scope, limit: $1, offset: $2)
            }
        }
    }

    func loadMore() async {
        if let problem = await pages.loadMore(read: read) {
            await tell(problem)
        }
    }

    private func read(_ question: Question, limit: Int, offset: Int) async -> Result<HiringLinkList, APIProblem> {
        await api.hiringLinks(scope, roleID: question.role, status: question.status, limit: limit, offset: offset)
    }

    func startNew() {
        created = nil
        guard !write.isLocked else { return }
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
        guard context.isCurrent(), errors.isEmpty, !isLocked, !write.savedEarlier, let roleID,
              linkableRoles.contains(where: { $0.id == roleID }) else { return }
        let draft = HiringLinkDraft(
            roleID: roleID, label: HiringInput.clean(label),
            labelArabic: HiringInput.clean(labelArabic).nilIfEmpty, channel: channel, isDefault: isDefault
        )
        created = await write.runReviewed(context, reload: reload) { [api, scope] key in
            await api.createHiringLink(scope, key: key, draft)
        }
        // The session was told already; only the screen is left to clear.
        if let problem = write.problem {
            await forget(problem)
        }
    }

    func edited() {
        if !write.isLocked, !write.savedEarlier {
            write.clear()
        }
    }

    private func tell(_ problem: APIProblem) async {
        guard context.isCurrent() else { retire(); return }
        if problem.concernsSession {
            report(problem)
        }
        await forget(problem)
    }

    private func forget(_ problem: APIProblem) async {
        guard problem.removesAccess else { return }
        created = nil
        await pages.refuse(problem)
        await rolePages.refuse(problem)
    }
}
