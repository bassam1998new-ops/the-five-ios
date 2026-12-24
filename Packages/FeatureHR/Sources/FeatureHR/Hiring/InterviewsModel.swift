import CoreAuth
import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class InterviewsModel {
    typealias Write = SafeWrite<HiringInterviewChange, HiringInterview>

    enum Notice: Equatable {
        case saved(UUID)
        case changedElsewhere(String?)
    }

    let list = LiveLoad<HiringInterviewList>()
    var showsPast = false
    private(set) var writes: [UUID: Write] = [:]
    private(set) var notice: Notice?
    /// Kept while a booking is not confirmed, so it cannot be booked twice.
    private var forms: [String: InterviewFormModel] = [:]

    @ObservationIgnored let api: LiveAPI
    @ObservationIgnored let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void

    init(context: HRFeatureContext) {
        api = context.api
        scope = context.scope
        report = context.report
    }

    func reload() async {
        if let problem = await list.load({ [api, scope] in await api.hiringInterviews(scope) }) {
            await tell(problem)
        }
    }

    /// Learns whether this person may open interviews. A refusal here is not news to them.
    func probe() async {
        await list.load { [api, scope] in await api.hiringInterviews(scope) }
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
        let key = seed.applicationID?.uuidString ?? ""
        return keep(key) {
            InterviewFormModel(api: api, scope: scope, seed: seed) { [weak self] in await self?.saved($0) }
        }
    }

    func form(rescheduling interview: HiringInterview) -> InterviewFormModel {
        keep("reschedule-" + interview.id.uuidString) {
            InterviewFormModel(api: api, scope: scope, rescheduling: interview) { [weak self] in
                await self?.saved($0)
            }
        }
    }

    private func keep(_ key: String, _ make: () -> InterviewFormModel) -> InterviewFormModel {
        if let form = forms[key], form.isLocked {
            return form
        }
        let form = make()
        forms[key] = form
        return form
    }

    func change(_ id: UUID, _ change: HiringInterviewChange) async {
        guard interview(id)?.status.isOpen == true else { return }
        let write = writes[id] ?? makeWrite(id)
        guard !write.isSending, write.unconfirmedDraft == nil else { return }
        writes[id] = write
        notice = nil
        await write.send(change)
    }

    private func makeWrite(_ id: UUID) -> Write {
        Write { [weak self, api, scope] change, key in
            let result = await api.updateHiringInterview(scope, key: key, id: id, change)
            await self?.settle(id, result)
            return result
        }
    }

    private func settle(_ id: UUID, _ result: Result<HiringInterview, APIProblem>) async {
        guard writes[id] != nil else { return }
        switch result {
        case .success:
            writes[id] = nil
            notice = .saved(id)
            await reload()
        case let .failure(problem):
            await tell(problem)
            if [.notFound, .conflict].contains(problem.kind) {
                writes[id] = nil
                notice = .changedElsewhere(problem.message)
                await reload()
            }
        }
    }

    private func saved(_ result: Result<HiringInterview, APIProblem>) async {
        switch result {
        case let .success(interview):
            notice = .saved(interview.id)
            await reload()
        case let .failure(problem):
            await tell(problem)
            if [.notFound, .conflict].contains(problem.kind) {
                await reload()
            }
        }
    }

    private func tell(_ problem: APIProblem) async {
        if problem.concernsSession {
            report(problem)
        }
        if problem.removesAccess {
            await forget(problem)
        }
    }

    func forget(_ problem: APIProblem) async {
        writes.values.forEach { $0.retire() }
        writes = [:]
        forms = [:]
        notice = nil
        await list.refuse(problem)
    }
}
