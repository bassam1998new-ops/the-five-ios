import CoreNetwork
import Foundation
import Observation

/// The bounded list of past chats and the one that is open. Archive has no server retry key.
@MainActor
@Observable
final class DinaModel {
    let context: HRFeatureContext
    let chat: DinaChatModel
    let files: DinaFilesModel
    let conversations = LiveLoad<[DinaConversation]>()
    private(set) var deletedOne = false
    private(set) var archiveNotice: String?
    private(set) var archiveProblem: APIProblem?
    private(set) var pendingArchive: DinaConversation?
    private(set) var archiving = false
    private(set) var isRetired = false
    var query = ""

    init(context: HRFeatureContext, ask: DinaChatModel.Ask? = nil) {
        self.context = context
        chat = DinaChatModel(context: context, ask: ask)
        files = DinaFilesModel(context: context)
        chat.accessLost = { [weak self] problem in self?.retire(problem) }
        context.onRetirement { [weak self] in self?.retire() }
    }

    var copy: DinaCopy {
        DinaCopy(language: context.language)
    }

    private var admitted: Bool {
        !isRetired && context.has(.dina)
    }

    private var api: LiveAPI {
        context.api.dinaAdmitted { [weak self] in self?.admitted == true }
    }

    var retirementProblem: APIProblem? {
        isRetired ? conversations.problem : nil
    }

    var current: Bool {
        admitted && !conversations.isLoading && conversations.problem == nil && conversations.value != nil
    }

    func title(_ conversation: DinaConversation) -> String {
        let title = conversation.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? copy("chat.untitled") : title
    }

    func visible(_ rows: [DinaConversation]) -> [DinaConversation] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return rows.filter { row in
            search.isEmpty || title(row).range(
                of: search, options: [.caseInsensitive, .diacriticInsensitive], locale: context.language.locale
            ) != nil
        }
    }

    func canOpen(_ row: DinaConversation) -> Bool {
        current && !archiving && pendingArchive == nil && conversations.value?.contains(row) == true
    }

    func load() async {
        guard admitted else { return }
        let api = api
        let problem = await conversations.load { [context] in await api.dinaConversations(context.scope) }
        guard admitted, !Task.isCancelled else { return }
        if let problem { note(problem) } else { await chat.loadLimits() }
    }

    /// The exact row shown in review must still be the current server record. No DELETE is retried.
    func delete(_ reviewed: DinaConversation) async {
        guard canOpen(reviewed), !chat.isAnswering else { return }
        archiving = true
        defer { archiving = false }
        deletedOne = false
        archiveNotice = nil
        archiveProblem = nil
        switch await api.dinaConversation(context.scope, id: reviewed.id) {
        case let .success(detail):
            guard admitted, !Task.isCancelled else { return }
            guard detail.record == reviewed else {
                archiveNotice = copy("chat.archive.changed")
                await load()
                return
            }
        case let .failure(problem):
            guard admitted, !Task.isCancelled else { return }
            archiveProblem = problem
            note(problem)
            if problem.kind == .notFound { await load() }
            return
        }
        let result = await api.deleteDinaConversation(context.scope, key: UUID(), id: reviewed.id)
        guard admitted, !Task.isCancelled else { return }
        switch result {
        case .success:
            deletedOne = true
            if chat.conversationID == reviewed.id { await chat.startNew() }
            await load()
            // A server receipt is not proof the recent list was refreshed.
            if admitted, !current || conversations.value?.contains(where: { $0.id == reviewed.id }) == true {
                archiveNotice = copy("chat.archive.refresh")
                conversations.retire(APIProblem(.outcomeUnknown))
            }
        case let .failure(problem):
            if problem.leavesWriteUnconfirmed || problem.kind == .savedEarlier {
                pendingArchive = reviewed
            } else {
                archiveProblem = problem
                note(problem)
                if problem.kind == .notFound { await load() }
            }
        }
    }

    /// The recent list is capped at 50, so absence there proves nothing. Read this exact ID once.
    func checkArchive() async {
        guard admitted, !archiving, let reviewed = pendingArchive else { return }
        archiving = true
        defer { archiving = false }
        archiveProblem = nil
        let result = await api.dinaConversation(context.scope, id: reviewed.id)
        guard admitted, !Task.isCancelled else { return }
        switch result {
        case .success:
            pendingArchive = nil
            archiveNotice = copy("chat.archive.stillListed")
            await load()
        case let .failure(problem) where problem.kind == .notFound:
            pendingArchive = nil
            archiveNotice = copy("chat.archive.noLongerListed")
            if chat.conversationID == reviewed.id { await chat.startNew() }
            await load()
        case let .failure(problem):
            archiveProblem = problem
            note(problem)
        }
    }

    private func retire(_ problem: APIProblem = APIProblem(.signedOut)) {
        guard !isRetired else { return }
        isRetired = true
        archiving = false
        chat.forget()
        files.retire(problem)
        conversations.retire(problem)
        pendingArchive = nil
        archiveProblem = nil
        archiveNotice = nil
        deletedOne = false
        query = ""
    }

    private func note(_ problem: APIProblem) {
        guard [.signedOut, .denied, .updateRequired, .notAvailable].contains(problem.kind) else { return }
        retire(problem)
        context.report(problem)
    }
}
