import CoreAuth
import CoreNetwork
import Foundation
import Observation

/// Candidates, their applications and stage moves. The list page and the pipeline share it.
@MainActor
@Observable
final class CandidatesModel {
    enum Notice: Equatable {
        case moved(String, from: HiringStage, to: HiringStage)
        /// Someone moved them first. Nothing was changed by this move.
        case stale(String, now: HiringStage)
        /// They are already where this move would have put them, but no receipt says this move did it.
        case already(String, HiringStage)
        case gone(String?)
        /// The answer was lost. Reading the person again shows them in the stage that was asked for.
        case found(String, HiringStage)
        /// The answer was lost and the move is not there.
        case notFound(String, still: HiringStage)
        /// The stage could not be checked, so nothing was sent.
        case notSent(String?)
    }

    struct Entry: Identifiable, Equatable {
        let candidate: HiringCandidate
        let application: HiringApplication
        var id: UUID {
            application.id
        }
    }

    /// Stages come only with one candidate at a time, so this many are read at most.
    static let indexLimit = 200

    struct Question: HiringQuestion {
        var roleID: UUID?
        var stage: HiringStage?
        var search: String
        var archived = false
    }

    let pages: HiringPages<Question, HiringCandidateList>
    let detail = LiveLoad<HiringCandidateDetail>()
    /// Only for role names. A person without it still sees candidates.
    let rolePages = HiringPages<HiringNoQuestion, HiringRoleList>()
    let interviews: InterviewsModel
    let admission: HiringWriteAdmission
    let uploadsEnabled: Bool
    let intakeAbility = LiveLoad<Bool>()
    var query = ""
    var showsArchived = false
    /// The server answers the archived list to this person.
    private(set) var seesArchived = false
    var stageFilter: HiringStage?
    var roleFilter: UUID?
    var boardStage = HiringStage.applied
    private(set) var applications: [UUID: [HiringApplication]] = [:]
    private(set) var indexProblem: APIProblem?
    private(set) var isIndexing = false
    /// Moves whose answer was lost and that could not be checked yet, by application.
    private(set) var unchecked: [UUID: HiringStageMove] = [:]
    private(set) var checking: Set<UUID> = []
    private(set) var notice: Notice?

    @ObservationIgnored let context: HRFeatureContext
    @ObservationIgnored let api: LiveAPI
    @ObservationIgnored let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void
    @ObservationIgnored private var indexTicket = UUID()
    @ObservationIgnored var cvModels: [UUID: CandidateCVModel] = [:]
    @ObservationIgnored var applicationInterviewModels: [UUID: ApplicationInterviewsModel] = [:]
    @ObservationIgnored weak var activeOffer: ApplicationOfferModel?
    @ObservationIgnored weak var activeStageHistory: ApplicationStageHistoryModel?
    private(set) var accessEpoch = UUID()

    init(context: HRFeatureContext, pageSize: Int = 50, admission: HiringWriteAdmission = .held) {
        pages = HiringPages(pageSize: pageSize)
        self.admission = admission
        uploadsEnabled = context.has(.uploads)
        self.context = context
        api = context.currentWorkAPI
        scope = context.scope
        report = context.report
        interviews = InterviewsModel(context: context)
        _ = context.onRetirement { [weak self] in self?.retireScope() }
    }

    // MARK: Moving

    /// Moves that must be checked before anything else is sent for that application.
    var uncheckedMoves: [HiringStageMove] {
        unchecked.values.sorted { $0.applicationID.uuidString < $1.applicationID.uuidString }
    }

    func isBusy(_ application: UUID) -> Bool {
        checking.contains(application) || unchecked[application] != nil
    }

    /// The request names no expected stage, so the stage is read again just before sending.
    func move(_ move: HiringStageMove) async {
        let id = move.applicationID
        guard admission.stageMoves.contains(id), !isBusy(id), move.to != move.from,
              HiringStage.known.contains(move.to), (move.reason?.utf16.count ?? 0) <= 500,
              !move.notifyCandidate || (admission.stageEmails.contains(id) && move.expectedEmail != nil)
        else { return }
        checking.insert(id)
        defer { checking.remove(id) }
        notice = nil
        guard await isStill(move) else { return }
        await settle(move, api.moveCandidate(scope, move))
    }

    private func isStill(_ move: HiringStageMove) async -> Bool {
        let cvRead = beginSelectedCVRead(move.candidateID)
        defer { if let (cv, ticket) = cvRead { cv.finishParentDetailRead(ticket) } }
        switch await api.hiringCandidate(scope, id: move.candidateID) {
        case let .failure(problem):
            await tell(problem)
            if !problem.removesAccess {
                notice = problem.kind == .notFound ? .gone(problem.message) : .notSent(problem.message)
            }
            return false
        case let .success(current):
            adopt(current)
            guard let application = current.applications.first(where: { $0.id == move.applicationID }),
                  !application.isArchived, !current.candidate.isArchived
            else {
                notice = .gone(nil)
                return false
            }
            guard application.stage == move.from else {
                notice = .stale(current.candidate.name, now: application.stage)
                return false
            }
            if move.notifyCandidate, current.candidate.email != move.expectedEmail {
                notice = .notSent(nil)
                return false
            }
            return true
        }
    }

    private func settle(_ move: HiringStageMove, _ result: Result<HiringStageReceipt, APIProblem>) async {
        let name = candidate(move.candidateID)?.name ?? ""
        switch result {
        case let .success(receipt):
            notice = .moved(name, from: receipt.from, to: receipt.to)
            await refresh(move.candidateID)
        case let .failure(problem):
            await tell(problem)
            guard !problem.removesAccess else { return }
            if problem.leavesWriteUnconfirmed {
                unchecked[move.applicationID] = move
                await read(move, name: name)
            } else if [.notFound, .conflict].contains(problem.kind) {
                await refresh(move.candidateID)
                notice = outcome(of: move, name: name, refusal: problem.message)
            } else {
                notice = .notSent(problem.message)
            }
        }
    }

    /// Reads the person again for a move whose answer was lost. Nothing is sent.
    func check(_ application: UUID) async {
        guard let move = unchecked[application], !checking.contains(application) else { return }
        checking.insert(application)
        defer { checking.remove(application) }
        await read(move, name: candidate(move.candidateID)?.name ?? "")
    }

    private func read(_ move: HiringStageMove, name: String) async {
        let problem = await refresh(move.candidateID)
        guard unchecked[move.applicationID] != nil else { return }
        if let problem, problem.kind != .notFound {
            return
        }
        unchecked[move.applicationID] = nil
        let stage = applications[move.candidateID]?.first { $0.id == move.applicationID }?.stage
        switch stage {
        case move.to: notice = .found(name, move.to)
        case move.from: notice = .notFound(name, still: move.from)
        case let other?: notice = .stale(name, now: other)
        case nil: notice = .gone(problem?.message)
        }
    }

    private func outcome(of move: HiringStageMove, name: String, refusal: String?) -> Notice {
        let application = applications[move.candidateID]?.first { $0.id == move.applicationID }
        guard let stage = application?.stage else { return .gone(refusal) }
        if stage == move.from {
            return .notSent(refusal)
        }
        return stage == move.to ? .already(name, stage) : .stale(name, now: stage)
    }

    @discardableResult
    private func refresh(_ candidate: UUID) async -> APIProblem? {
        let cvRead = beginSelectedCVRead(candidate)
        defer { if let (cv, ticket) = cvRead { cv.finishParentDetailRead(ticket) } }
        switch await api.hiringCandidate(scope, id: candidate) {
        case let .success(value):
            adopt(value)
            return nil
        case let .failure(problem):
            // Better to show no stage than the old one.
            applications[candidate] = nil
            indexProblem = problem
            await tell(problem)
            return problem
        }
    }

    private func beginSelectedCVRead(_ id: UUID) -> (CandidateCVModel, UUID)? {
        guard detail.value?.candidate.id == id, let cv = cvModels[id] else { return nil }
        return (cv, cv.beginParentDetailRead())
    }

    private func adopt(_ value: HiringCandidateDetail) {
        applications[value.candidate.id] = value.applications
        if detail.value?.candidate.id == value.candidate.id {
            // A stage read can replace the selected record even if it began on another page.
            // The CV section offers an explicit fresh rights recheck; do not add an await to a stage write.
            cvModels[value.candidate.id]?.invalidateRights()
            activeStageHistory?.invalidate(APIProblem(.conflict))
            detail.replace(value)
        }
    }

    // MARK: Access

    func tell(_ problem: APIProblem) async {
        guard context.isCurrent() else { retireScope(); return }
        if problem.concernsSession {
            report(problem)
        }
        if problem.removesAccess {
            await forget(problem)
        }
    }

    /// Nothing about a person stays in memory once they may not be seen.
    private func forget(_ problem: APIProblem) async {
        retireChildren(problem)
        indexTicket = UUID()
        isIndexing = false
        unchecked = [:]
        applications = [:]
        notice = nil
        query = ""
        showsArchived = false
        seesArchived = false
        await pages.refuse(problem)
        await detail.refuse(problem)
        await rolePages.refuse(problem)
        await intakeAbility.refuse(problem)
        await interviews.forget(problem)
    }
}

extension CandidatesModel {
    private func retireScope() {
        let problem = APIProblem(.denied)
        retireChildren(problem)
        pages.retire(problem)
        rolePages.retire(problem)
        detail.retire(problem)
        intakeAbility.retire(problem)
        indexTicket = UUID()
        applications = [:]
        isIndexing = false
        indexProblem = problem
        seesArchived = false
        unchecked = [:]
        checking = []
        notice = nil
    }

    private func retireChildren(_ problem: APIProblem) {
        accessEpoch = UUID()
        activeOffer?.invalidate(problem)
        activeStageHistory?.invalidate(problem)
        for cv in cvModels.values { cv.retire() }
        cvModels = [:]
        for history in applicationInterviewModels.values { history.retire() }
        applicationInterviewModels = [:]
    }
}

extension CandidatesModel {
    // MARK: Reading

    func open(_ id: UUID, fresh: Bool = true) async {
        // Even a same-ID record read withdraws all earlier CV preview admissions before its first await.
        let cv = cvModels[id]
        let ticket = cv?.beginParentDetailRead()
        for other in cvModels.values where other.candidate != id { other.invalidateRights() }
        activeStageHistory?.invalidate(APIProblem(.conflict))
        let fresh = fresh || detail.value?.candidate.id != id
        let problem = await detail.load(fresh: fresh) { [api, scope] in await api.hiringCandidate(scope, id: id) }
        let currentCV = if let cv, let ticket { cv.finishParentDetailRead(ticket) } else { false }
        if let problem {
            await tell(problem)
        } else if let value = detail.value, value.candidate.id == id {
            applications[id] = value.applications
            if currentCV, let cv, let ticket, cvModels[id] === cv {
                await cv.reloadAfterParentDetail(ticket)
            }
        }
    }

    /// Reads each candidate's applications, a few at a time. A partial answer is never counted.
    func loadStages() async {
        let ticket = UUID()
        indexTicket = ticket
        isIndexing = true
        indexProblem = nil
        let ids = indexed.map(\.id)
        var found: [UUID: [HiringApplication]] = [:]
        for start in stride(from: 0, to: ids.count, by: 4) {
            let batch = Array(ids[start ..< min(start + 4, ids.count)])
            let results = await read(batch)
            guard ticket == indexTicket, !Task.isCancelled else { return }
            for (id, result) in results {
                switch result {
                case let .success(value): found[id] = value.applications
                case let .failure(problem) where problem.kind == .notFound: found[id] = []
                case let .failure(problem):
                    isIndexing = false
                    indexProblem = problem
                    await tell(problem)
                    return
                }
            }
        }
        applications = found
        isIndexing = false
    }

    private func read(_ ids: [UUID]) async -> [(UUID, Result<HiringCandidateDetail, APIProblem>)] {
        await withTaskGroup(of: (UUID, Result<HiringCandidateDetail, APIProblem>).self) { group in
            for id in ids {
                group.addTask { [api, scope] in await (id, api.hiringCandidate(scope, id: id)) }
            }
            var results: [(UUID, Result<HiringCandidateDetail, APIProblem>)] = []
            for await result in group {
                results.append(result)
            }
            return results
        }
    }

    var indexed: [HiringCandidate] {
        let all = list.value?.candidates ?? []
        return Array(all.sorted { $0.updatedAt > $1.updatedAt }.prefix(Self.indexLimit))
    }

    var hasStages: Bool {
        !isIndexing && indexProblem == nil && indexed.allSatisfy { applications[$0.id] != nil }
    }

    /// More people than the stages were read for, so counts cover only some of them.
    var stagesArePartial: Bool {
        guard let list = list.value else { return false }
        return list.total > Self.indexLimit || list.total > list.candidates.count
    }

    // MARK: Archived

    /// Asks for the archived list once, so the choice is offered only to someone it is answered to.
    func askForArchived() async {
        let answer = await api.hiringCandidates(scope, archived: true, limit: 1)
        guard context.isCurrent(), !Task.isCancelled else { return }
        switch answer {
        case .success:
            seesArchived = true
        case let .failure(problem) where problem.kind == .denied:
            seesArchived = false
            showsArchived = false
        case .failure:
            break
        }
    }
}
