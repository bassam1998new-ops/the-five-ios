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

    typealias Write = SafeWrite<HiringStageMove, HiringStageReceipt>

    /// Stages come only with one candidate at a time, so this many are read at most.
    static let indexLimit = 200

    let list = LiveLoad<HiringCandidateList>()
    let detail = LiveLoad<HiringCandidateDetail>()
    /// Only for role names. A person without it still sees candidates.
    let roles = LiveLoad<HiringRoleList>()
    let interviews: InterviewsModel
    var query = ""
    var showsArchived = false
    var stageFilter: HiringStage?
    var roleFilter: UUID?
    var boardStage = HiringStage.applied
    private(set) var applications: [UUID: [HiringApplication]] = [:]
    private(set) var indexProblem: APIProblem?
    private(set) var isIndexing = false
    private(set) var writes: [UUID: Write] = [:]
    private(set) var moves: [UUID: HiringStageMove] = [:]
    private(set) var checking: Set<UUID> = []
    private(set) var notice: Notice?

    @ObservationIgnored let api: LiveAPI
    @ObservationIgnored let scope: SessionScope
    @ObservationIgnored private let report: @MainActor (APIProblem) -> Void
    @ObservationIgnored private var indexTicket = UUID()

    init(context: HRFeatureContext) {
        api = context.api
        scope = context.scope
        report = context.report
        interviews = InterviewsModel(context: context)
    }

    // MARK: Reading

    func reload() async {
        let problem = await list.load { [api, scope] in await api.hiringCandidates(scope) }
        if let problem {
            await tell(problem)
        }
        if list.value != nil {
            await roles.load { [api, scope] in await api.hiringRoles(scope) }
            await interviews.probe()
        }
    }

    func open(_ id: UUID, fresh: Bool = true) async {
        let fresh = fresh || detail.value?.candidate.id != id
        let problem = await detail.load(fresh: fresh) { [api, scope] in await api.hiringCandidate(scope, id: id) }
        if let problem {
            await tell(problem)
        } else if let value = detail.value, value.candidate.id == id {
            applications[id] = value.applications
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

    // MARK: Moving

    /// Moves that must be checked before anything else is sent for that application.
    var unconfirmedMoves: [HiringStageMove] {
        moves.values.filter { writes[$0.applicationID]?.unconfirmedDraft != nil }
            .sorted { $0.applicationID.uuidString < $1.applicationID.uuidString }
    }

    func isBusy(_ application: UUID) -> Bool {
        checking.contains(application) || writes[application]?.isSending == true
            || writes[application]?.unconfirmedDraft != nil
    }

    /// The request names no expected stage, so the stage is read again just before sending.
    func move(_ move: HiringStageMove) async {
        let id = move.applicationID
        guard !isBusy(id), move.to != move.from, HiringStage.known.contains(move.to),
              (move.reason?.utf16.count ?? 0) <= 500
        else { return }
        checking.insert(id)
        defer { checking.remove(id) }
        notice = nil
        guard await isStill(move) else { return }
        let write = writes[id] ?? makeWrite(move)
        writes[id] = write
        moves[id] = move
        await write.send(move)
    }

    private func isStill(_ move: HiringStageMove) async -> Bool {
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
            return true
        }
    }

    private func makeWrite(_ move: HiringStageMove) -> Write {
        Write { [weak self, api, scope] draft, key in
            let result = await api.moveCandidate(scope, key: key, draft)
            // Handled here so that a first send and a later status check behave the same.
            await self?.settle(draft, result)
            return result
        }
    }

    private func settle(_ move: HiringStageMove, _ result: Result<HiringStageReceipt, APIProblem>) async {
        let id = move.applicationID
        guard writes[id] != nil else { return }
        let name = candidate(move.candidateID)?.name ?? ""
        switch result {
        case let .success(receipt):
            writes[id] = nil
            moves[id] = nil
            notice = .moved(name, from: receipt.from, to: receipt.to)
            await refresh(move.candidateID)
        case let .failure(problem):
            await tell(problem)
            guard !problem.leavesWriteUnconfirmed, !problem.removesAccess else { return }
            writes[id] = nil
            moves[id] = nil
            guard [.notFound, .conflict].contains(problem.kind) else {
                notice = .notSent(problem.message)
                return
            }
            await refresh(move.candidateID)
            notice = outcome(of: move, name: name, refusal: problem.message)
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

    private func refresh(_ candidate: UUID) async {
        switch await api.hiringCandidate(scope, id: candidate) {
        case let .success(value):
            adopt(value)
        case let .failure(problem):
            // Better to show no stage than the old one.
            applications[candidate] = nil
            indexProblem = problem
            await tell(problem)
        }
    }

    private func adopt(_ value: HiringCandidateDetail) {
        applications[value.candidate.id] = value.applications
        if detail.value?.candidate.id == value.candidate.id {
            detail.replace(value)
        }
    }

    // MARK: Access

    private func tell(_ problem: APIProblem) async {
        if problem.concernsSession {
            report(problem)
        }
        if problem.removesAccess {
            await forget(problem)
        }
    }

    /// Nothing about a person stays in memory once they may not be seen.
    private func forget(_ problem: APIProblem) async {
        indexTicket = UUID()
        isIndexing = false
        writes.values.forEach { $0.retire() }
        writes = [:]
        moves = [:]
        applications = [:]
        notice = nil
        query = ""
        await list.refuse(problem)
        await detail.refuse(problem)
        await roles.refuse(problem)
        await interviews.forget(problem)
    }
}
