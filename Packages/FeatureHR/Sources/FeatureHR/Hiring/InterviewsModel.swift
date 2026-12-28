import CoreAuth
import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class InterviewsModel {
    enum Notice: Equatable {
        case saved(UUID)
        case changedElsewhere(String?)
    }

    /// Read in full: the server sends the oldest first, so a first page alone would hide what is coming.
    let pages = HiringPages<HiringNoQuestion, HiringInterviewList>()
    var showsPast = false
    private(set) var notice: Notice?
    /// New times that could not be checked stay, so the sheet reopens where it was.
    private var forms: [UUID: InterviewFormModel] = [:]
    private var newForm: InterviewFormModel?

    @ObservationIgnored let context: HRFeatureContext
    @ObservationIgnored let api: LiveAPI
    @ObservationIgnored let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void

    init(context: HRFeatureContext) {
        self.context = context
        api = context.currentWorkAPI
        scope = context.scope
        report = context.report
        _ = context.onRetirement { [weak self] in self?.retireRead() }
    }

    private func retireRead() {
        pages.retire(APIProblem(.denied))
        forms = [:]
        newForm = nil
        notice = nil
    }

    var list: LiveLoad<HiringInterviewList> {
        pages.load
    }

    private var everything: Int {
        HiringPages<HiringNoQuestion, HiringInterviewList>.everything
    }

    func reload() async {
        if let problem = await pages.reload(HiringNoQuestion(), atLeast: everything, read: read) {
            await tell(problem)
        }
    }

    /// Learns whether this person may open interviews. A refusal here is not news to them.
    func probe() async {
        _ = await pages.reload(HiringNoQuestion(), atLeast: everything, read: read)
    }

    func loadMore() async {
        if let problem = await pages.loadMore(read: read) {
            await tell(problem)
        }
    }

    private func read(
        _: HiringNoQuestion, limit: Int, offset: Int
    ) async -> Result<HiringInterviewList, APIProblem> {
        guard !isRetired else { return .failure(APIProblem(.signedOut)) }
        let result = await api.hiringInterviews(scope, limit: limit, offset: offset)
        return isRetired ? .failure(APIProblem(.signedOut)) : result
    }

    func upcoming(now: Date = Date()) -> [HiringInterview] {
        shown.filter { isAhead($0, now) }.sorted { ($0.startsAt ?? .distantFuture) < ($1.startsAt ?? .distantFuture) }
    }

    func past(now: Date = Date()) -> [HiringInterview] {
        shown.filter { !isAhead($0, now) }.sorted { ($0.startsAt ?? .distantPast) > ($1.startsAt ?? .distantPast) }
    }

    private var shown: [HiringInterview] {
        isRetired ? [] : (list.value?.interviews ?? []).filter { !$0.isArchived }
    }

    private func isAhead(_ interview: HiringInterview, _ now: Date) -> Bool {
        interview.status.isOpen && (interview.endsAt ?? interview.startsAt).map { $0 >= now } != false
    }

    func interview(_ id: UUID) -> HiringInterview? {
        isRetired ? nil : list.value?.interviews.first { $0.id == id }
    }

    func form(for seed: InterviewFormModel.Seed) -> InterviewFormModel {
        if let newForm, newForm.creation.isLocked { return newForm }
        let form = InterviewFormModel(owner: self, seed: seed)
        newForm = form
        return form
    }

    func form(rescheduling interview: HiringInterview) -> InterviewFormModel {
        if let form = forms[interview.id], form.isLocked {
            return form
        }
        let form = InterviewFormModel(owner: self, rescheduling: interview)
        forms[interview.id] = form
        return form
    }

    var isRetired: Bool { !context.isCurrent() || context.interviewIntentStore?.isRetired == true }

    var canChange: Bool {
        context.interviewIntentStore?.admits(context) == true
    }

    func intent(_ id: UUID) -> InterviewIntent? {
        context.interviewIntentStore?.existing(id, context: context)
    }

    func canReview(_ original: HiringInterview) -> Bool {
        guard canChange, intent(original.id)?.isLocked != true, let row = interview(original.id),
              list.problem == nil, !list.isLoading else { return false }
        return ApplicationInterviewDraft(original, change: .cancel).matches(row)
    }

    func allows(_ draft: ApplicationInterviewDraft) -> Bool {
        guard canChange, intent(draft.id)?.isLocked != true, let row = interview(draft.id),
              list.problem == nil, !list.isLoading else { return false }
        return draft.matches(row) && draft.canApply(to: row)
    }

    @discardableResult
    func change(_ draft: ApplicationInterviewDraft) async -> Bool {
        guard allows(draft), let intent = context.interviewIntentStore?.entry(draft.id, context: context) else {
            return false
        }
        notice = nil
        let confirmed = await intent.submit(draft, context: context, verify: verify)
        await afterAttempt(intent, confirmed: confirmed)
        return confirmed
    }

    @discardableResult
    func retry(_ id: UUID) async -> Bool {
        guard let intent = intent(id), canChange else { return false }
        let confirmed = await intent.retry(context: context, verify: verify)
        await afterAttempt(intent, confirmed: confirmed)
        return confirmed
    }

    private func afterAttempt(_ intent: InterviewIntent, confirmed: Bool) async {
        guard canChange, !Task.isCancelled else { return }
        if confirmed {
            await saved(intent.id)
        } else if let problem = intent.write.problem, problem.removesAccess {
            await tell(problem)
        } else {
            await reload()
        }
    }

    /// A fresh list verifies this exact reviewed row before either a first send or a same-key retry.
    private func verify(_ draft: ApplicationInterviewDraft) async -> Result<HiringInterview, APIProblem> {
        let selection = intent(draft.id)?.requiredSelection
        if let problem = await verifyCandidate(selection) { return .failure(problem) }
        let wanted = max(everything, list.value?.interviews.count ?? 0)
        let result = await pages.collect(HiringNoQuestion(), wanted, read)
        guard canChange, !Task.isCancelled else { return .failure(APIProblem(.signedOut)) }
        switch result {
        case let .success(value):
            guard let row = value.interviews.first(where: { $0.id == draft.id }),
                  row.applicationID == draft.applicationID
            else {
                return .failure(APIProblem(.notFound))
            }
            if let problem = await verifyCandidate(selection) { return .failure(problem) }
            guard canChange, !Task.isCancelled else { return .failure(APIProblem(.signedOut)) }
            return .success(row)
        case let .failure(problem):
            await tell(problem)
            return .failure(problem)
        }
    }

    /// Retrying a reviewed contextual action from this global view still needs that exact current application.
    private func verifyCandidate(_ selection: ApplicationInterviewSelection?) async -> APIProblem? {
        guard let selection else { return nil }
        let result = await api.hiringCandidate(scope, id: selection.candidateID)
        guard canChange, !Task.isCancelled else { return APIProblem(.signedOut) }
        switch result {
        case let .success(detail):
            let applications = detail.applications.filter { $0.id == selection.applicationID }
            guard detail.candidate.id == selection.candidateID, !detail.candidate.isArchived,
                  applications.count == 1, let application = applications.first,
                  application.roleID == selection.roleID, !application.isArchived else { return APIProblem(.denied) }
            return nil
        case let .failure(problem):
            await tell(problem)
            return problem
        }
    }

    func saved(_ id: UUID) async {
        notice = .saved(id)
        await reload()
    }

    func tell(_ problem: APIProblem) async {
        guard context.isCurrent() else { retireRead(); return }
        if problem.concernsSession {
            report(problem)
        }
        if problem.removesAccess {
            await forget(problem)
        }
    }

    func forget(_ problem: APIProblem) async {
        if [.signedOut, .updateRequired].contains(problem.kind) { context.interviewIntentStore?.retire() }
        forms = [:]
        notice = nil
        await pages.refuse(problem)
    }
}
