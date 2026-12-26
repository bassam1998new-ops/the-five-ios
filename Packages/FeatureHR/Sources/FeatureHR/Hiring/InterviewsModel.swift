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
    private(set) var writes: [UUID: RepeatableWrite] = [:]
    private(set) var notice: Notice?
    /// New times that could not be checked stay, so the sheet reopens where it was.
    private var forms: [UUID: InterviewFormModel] = [:]

    @ObservationIgnored let context: HRFeatureContext
    @ObservationIgnored let api: LiveAPI
    @ObservationIgnored let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void

    init(context: HRFeatureContext) {
        self.context = context
        api = context.api
        scope = context.scope
        report = context.report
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
        await api.hiringInterviews(scope, limit: limit, offset: offset)
    }

    func upcoming(now: Date = Date()) -> [HiringInterview] {
        shown.filter { isAhead($0, now) }.sorted { ($0.startsAt ?? .distantFuture) < ($1.startsAt ?? .distantFuture) }
    }

    func past(now: Date = Date()) -> [HiringInterview] {
        shown.filter { !isAhead($0, now) }.sorted { ($0.startsAt ?? .distantPast) > ($1.startsAt ?? .distantPast) }
    }

    private var shown: [HiringInterview] {
        (list.value?.interviews ?? []).filter { !$0.isArchived }
    }

    private func isAhead(_ interview: HiringInterview, _ now: Date) -> Bool {
        interview.status.isOpen && (interview.endsAt ?? interview.startsAt).map { $0 >= now } != false
    }

    func interview(_ id: UUID) -> HiringInterview? {
        list.value?.interviews.first { $0.id == id }
    }

    func form(for seed: InterviewFormModel.Seed) -> InterviewFormModel {
        InterviewFormModel(owner: self, seed: seed)
    }

    func form(rescheduling interview: HiringInterview) -> InterviewFormModel {
        if let form = forms[interview.id], form.isLocked {
            return form
        }
        let form = InterviewFormModel(owner: self, rescheduling: interview)
        forms[interview.id] = form
        return form
    }

    func change(_ id: UUID, _ change: HiringInterviewChange) async {
        guard interview(id)?.status.isOpen == true else { return }
        let write = writes[id] ?? RepeatableWrite()
        guard !write.isLocked else { return }
        writes[id] = write
        notice = nil
        let send: @MainActor () async -> Result<HiringInterview, APIProblem> = { [api, scope] in
            await api.updateHiringInterview(scope, id: id, change)
        }
        let isThere: RepeatableWrite.Check = { [weak self] in
            await self?.check(id, change) ?? .failure(APIProblem(.unreachable))
        }
        let result = await write.run(send, check: isThere)
        switch result {
        case .success:
            writes[id] = nil
            await saved(id)
        case let .failure(problem):
            await tell(problem)
            if [.notFound, .conflict].contains(problem.kind) {
                writes[id] = nil
                notice = .changedElsewhere(problem.message)
                await reload()
            }
        case nil:
            break
        }
    }

    /// Reads the interviews again and shows what they say now. There is no read of one interview.
    func check(_ id: UUID, _ change: HiringInterviewChange) async -> Result<Bool, APIProblem> {
        switch await pages.collect(HiringNoQuestion(), everything, read) {
        case let .success(value):
            list.replace(value)
            guard let interview = interview(id) else { return .failure(APIProblem(.notFound)) }
            return .success(change.isApplied(to: interview))
        case let .failure(problem):
            await tell(problem)
            return .failure(problem)
        }
    }

    func saved(_ id: UUID) async {
        notice = .saved(id)
        await reload()
    }

    func tell(_ problem: APIProblem) async {
        if problem.concernsSession {
            report(problem)
        }
        if problem.removesAccess {
            await forget(problem)
        }
    }

    func forget(_ problem: APIProblem) async {
        writes = [:]
        forms = [:]
        notice = nil
        await pages.refuse(problem)
    }
}
