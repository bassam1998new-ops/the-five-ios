import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class DinaMemoryModel {
    static let limit = 2000

    let context: HRFeatureContext
    private(set) var memories = LiveLoad<[DinaMemory]>()
    private(set) var selection: DinaMemoryScope = .all
    private(set) var addition: SafeWrite<String, UUID>
    private(set) var notice: String?
    private(set) var removalProblem: APIProblem?
    private(set) var checkingRemoval = false
    private(set) var pendingRemoval: UUID?
    private(set) var isRetired = false
    var draft = ""
    var query = ""

    @ObservationIgnored private var epoch = UUID()
    @ObservationIgnored private var beforeAdd: Set<UUID> = []

    init(context: HRFeatureContext) {
        self.context = context
        addition = SafeWrite { _, _ in .failure(APIProblem(.unreachable)) }
        addition = SafeWrite { [weak self, context] text, key in
            guard let self, self.admitted else { return .failure(APIProblem(.signedOut)) }
            let epoch = epoch
            let result = await api.addDinaMemory(context.scope, key: key, text: text)
            guard self.admitted, self.epoch == epoch, !Task.isCancelled else {
                return .failure(APIProblem(.signedOut))
            }
            await settleAddition(text, result)
            return result
        }
        context.onRetirement { [weak self] in self?.retire() }
    }

    var copy: DinaCopy {
        DinaCopy(language: context.language)
    }

    var text: String {
        draft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var admitted: Bool {
        !isRetired && context.has(.dina)
    }

    private var api: LiveAPI {
        context.api.dinaAdmitted { [weak self] in self?.admitted == true }
    }

    var current: Bool {
        admitted && !memories.isLoading && memories.problem == nil && memories.value != nil
    }

    var busy: Bool {
        addition.isSending || checkingRemoval
    }

    var canSelect: Bool {
        admitted && !busy && addition.unconfirmedDraft == nil && pendingRemoval == nil
    }

    var canAdd: Bool {
        current && selection != .company && canSelect
            && !text.isEmpty && text.utf16.count <= Self.limit
    }

    func canForget(_ memory: DinaMemory) -> Bool {
        current && selection != .company && canSelect && memory.owner == .personal
            && memories.value?.contains(memory) == true
    }

    func visible(_ all: [DinaMemory]) -> [DinaMemory] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return all.filter { memory in
            search.isEmpty || memory.text.range(
                of: search, options: [.caseInsensitive, .diacriticInsensitive], locale: context.language.locale
            ) != nil
        }.sorted { first, second in
            first.updatedAt == second.updatedAt
                ? first.id.uuidString < second.id.uuidString : first.updatedAt > second.updatedAt
        }
    }

    func select(_ scope: DinaMemoryScope) async {
        guard canSelect, scope != selection else { return }
        selection = scope
        query = ""
        notice = nil
        removalProblem = nil
        memories = LiveLoad()
        await load()
    }

    func load() async {
        guard admitted else { return }
        let read = memories
        let api = api
        let filter = selection
        let problem = await read.load { [context] in await api.dinaMemories(context.scope, filter: filter) }
        guard memories === read, selection == filter, admitted, !Task.isCancelled else { return }
        if let problem {
            await note(problem)
        }
    }

    /// The view supplies the exact text it displayed in the review. Changing it requires another review.
    func add(_ reviewed: String? = nil) async {
        guard canAdd, reviewed == nil || reviewed == text else { return }
        let sent = text
        beforeAdd = Set(memories.value?.filter { $0.owner == .personal }.map(\.id) ?? [])
        notice = nil
        removalProblem = nil
        addition.clear()
        await addition.send(sent)
    }

    private func settleAddition(_ sent: String, _ result: Result<UUID, APIProblem>) async {
        if case let .failure(problem) = result, problem.kind != .savedEarlier {
            await note(problem)
            return
        }
        let epoch = epoch
        // A confirmed server receipt cannot be treated as a fresh list.
        await load()
        guard self.epoch == epoch, admitted, !Task.isCancelled else { return }
        let matching = memories.value?.filter {
            $0.owner == .personal && $0.text == sent && $0.kind == "context" && $0.sensitivity == "summary"
        } ?? []
        let present: Bool = switch result {
        case let .success(id): matching.contains { $0.id == id }
        case .failure: matching.filter { !beforeAdd.contains($0.id) }.count == 1
        }
        notice = copy(current && present ? "memory.added" : "memory.savedNotListed")
        if draft.trimmingCharacters(in: .whitespacesAndNewlines) == sent {
            draft = ""
        }
    }

    /// DELETE has no documented idempotency key. Never automatically repeat it after a lost answer.
    func forget(_ memory: DinaMemory) async {
        guard canForget(memory) else { return }
        checkingRemoval = true
        notice = nil
        removalProblem = nil
        defer { checkingRemoval = false }
        let epoch = epoch
        switch await api.dinaMemories(context.scope, filter: .personal) {
        case let .success(rows):
            guard admitted, self.epoch == epoch, !Task.isCancelled else { return }
            guard rows.contains(memory) else {
                notice = copy("memory.changed")
                await load()
                return
            }
        case let .failure(problem):
            guard admitted, self.epoch == epoch, !Task.isCancelled else { return }
            removalProblem = problem
            await memories.load { .failure(problem) }
            await note(problem)
            return
        }
        let result = await api.deleteDinaMemory(context.scope, key: UUID(), id: memory.id)
        guard admitted, self.epoch == epoch, !Task.isCancelled else { return }
        switch result {
        case .success:
            await load()
            guard admitted, self.epoch == epoch, !Task.isCancelled else { return }
            notice = copy(current && memories.value?.contains(where: { $0.id == memory.id }) == false
                ? "memory.forgotten" : "memory.removedNotRefreshed")
        case let .failure(problem):
            if problem.leavesWriteUnconfirmed || problem.kind == .savedEarlier {
                pendingRemoval = memory.id
            } else {
                removalProblem = problem
                await note(problem)
                if [.notFound, .conflict].contains(problem.kind) {
                    await load()
                }
            }
        }
    }

    /// An uncertain deletion is reconciled with a fresh read, not another destructive request.
    func checkRemoval() async {
        guard let id = pendingRemoval, !busy, admitted else { return }
        checkingRemoval = true
        defer { checkingRemoval = false }
        await load()
        guard current, pendingRemoval == id, !Task.isCancelled else { return }
        pendingRemoval = nil
        let stillListed = memories.value?.contains { $0.id == id } == true
        notice = copy(stillListed ? "memory.stillListed" : "memory.noLongerListed")
    }

    private func note(_ problem: APIProblem) async {
        guard [.signedOut, .denied, .updateRequired, .notAvailable].contains(problem.kind) else { return }
        retire(problem)
        context.report(problem)
    }

    private func retire(_ problem: APIProblem = APIProblem(.signedOut)) {
        guard !isRetired else { return }
        isRetired = true
        checkingRemoval = false
        epoch = UUID()
        addition.retire()
        beforeAdd = []
        draft = ""
        query = ""
        notice = nil
        pendingRemoval = nil
        removalProblem = nil
        memories.retire(problem)
    }
}
