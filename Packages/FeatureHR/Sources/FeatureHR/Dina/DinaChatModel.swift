import CoreNetwork
import Foundation
import Observation

/// One chat on screen and the answer arriving in it. Everything here is held in memory only.
@MainActor
@Observable
final class DinaChatModel {
    enum AnswerState: Equatable {
        case thinking, answering, complete
        case stopped(serverUnsure: Bool)
        case cutOff
        case refused(String?)
        case overLimit(String?)
        case failed(APIProblem)

        var isRunning: Bool {
            self == .thinking || self == .answering
        }
    }

    struct Entry: Identifiable, Equatable {
        let id: UUID
        let mine: Bool
        var text: String
        /// Nil for the person's own messages and for saved ones.
        var state: AnswerState?
        /// The message this answers, so it can be sent again on request.
        var prompt: String?
    }

    struct Announcement: Equatable {
        let id: UUID
        let text: String
    }

    typealias Ask = @MainActor (DinaAsk) -> AsyncStream<DinaStreamEvent>

    static let promptLimit = 8000

    private(set) var entries: [Entry] = []
    private(set) var conversationID: UUID?
    private(set) var limits: DinaLimits?
    /// Saved messages of an opened chat.
    private(set) var history = LiveLoad<[DinaMessage]>()
    /// Read out once when an answer ends, instead of every word.
    private(set) var announcement: Announcement?
    private(set) var historyBound = false
    private(set) var isRetired = false
    var draft = ""

    @ObservationIgnored var accessLost: @MainActor (APIProblem) -> Void = { _ in }
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var current: (entry: UUID, run: UUID?)?
    @ObservationIgnored private let context: HRFeatureContext
    @ObservationIgnored private let ask: Ask?
    @ObservationIgnored private var epoch = UUID()
    @ObservationIgnored private var limitsTicket = UUID()
    @ObservationIgnored private var historyTicket = UUID()

    init(context: HRFeatureContext, ask: Ask? = nil) {
        self.context = context
        self.ask = ask
        context.onRetirement { [weak self] in self?.forget() }
    }

    deinit {
        task?.cancel()
    }

    var copy: DinaCopy {
        DinaCopy(language: context.language)
    }

    private var admitted: Bool {
        !isRetired && context.has(.dina)
    }

    private func api(streaming: Bool = false) -> LiveAPI {
        context.api.dinaAdmitted(streaming: streaming) { [weak self] in self?.admitted == true }
    }

    var isAnswering: Bool {
        entries.last?.state?.isRunning == true
    }

    var isTooLong: Bool {
        draft.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count > Self.promptLimit
    }

    private var isHistoryReady: Bool {
        admitted && !history.isLoading && history.problem == nil
            && (conversationID == nil || history.value != nil || !entries.isEmpty)
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isTooLong && !isAnswering
            && isHistoryReady && limits?.isReached != true
    }

    var canChooseStarter: Bool {
        admitted && isHistoryReady && entries.isEmpty && conversationID == nil && !isAnswering
            && draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && limits?.isReached != true
    }

    /// Tapping a visible starter is an explicit question. Never overwrite an entered draft.
    func chooseStarter(_ starter: DinaStarter) async {
        guard canChooseStarter else { return }
        let prompt = copy(starter.promptKey)
        guard !prompt.isEmpty, prompt.utf16.count <= Self.promptLimit else { return }
        await start(prompt)
    }

    /// Resolve a rendered answer at the instant Copy is tapped. A displaced or retired turn,
    /// a changed answer, a person's prompt, and an answer still running can never be copied.
    func copyableText(_ reviewed: Entry) -> String? {
        guard admitted, !reviewed.mine, !reviewed.text.isEmpty, reviewed.state?.isRunning != true,
              entries.contains(reviewed) else { return nil }
        return reviewed.text
    }

    /// Only the latest answer that broke off or never arrived can be asked for again.
    func canSendAgain(_ entry: Entry) -> Bool {
        guard admitted, isHistoryReady, !isAnswering, entry.id == entries.last?.id,
              limits?.isReached != true else { return false }
        switch entry.state {
        case .cutOff, .failed: return true
        default: return false
        }
    }

    func startNew() async {
        guard admitted else { return }
        let running = halt()
        clear()
        await cancel(running)
    }

    func open(_ id: UUID) async {
        guard admitted, id != conversationID || entries.isEmpty else { return }
        let running = halt()
        clear()
        conversationID = id
        let selection = epoch
        await cancel(running)
        guard admitted, epoch == selection, conversationID == id else { return }
        await reloadHistory()
    }

    func send() async {
        guard canSend else { return }
        let prompt = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        draft = ""
        await start(prompt)
    }

    /// Always a tap by the person: the server may already hold the first copy.
    func sendAgain(_ entry: Entry) async {
        guard canSendAgain(entry), let prompt = entry.prompt else { return }
        await start(prompt)
    }

    func stop() async {
        await cancel(halt())
    }

    /// Ends the answer on this screen at once. Returns what may still be running on the server.
    private func halt() -> (entry: UUID, run: UUID?)? {
        guard let running = current, isAnswering else { return nil }
        current = nil
        task?.cancel()
        finish(running.entry, .stopped(serverUnsure: true))
        return running
    }

    private func cancel(_ halted: (entry: UUID, run: UUID?)?) async {
        guard admitted, let halted else { return }
        guard let run = halted.run else {
            finish(halted.entry, .stopped(serverUnsure: true))
            return
        }
        let result = await api().cancelDinaRun(context.scope, key: UUID(), runID: run)
        guard admitted, !Task.isCancelled else { return }
        // 404 says this run is no longer active, not that this tap cancelled it.
        switch result {
        case .success(true): finish(halted.entry, .stopped(serverUnsure: false))
        case .success(false): return
        case let .failure(problem):
            finish(halted.entry, .stopped(serverUnsure: true))
            note(problem)
        }
    }

    /// The person may no longer see any of this.
    func forget() {
        isRetired = true
        task?.cancel()
        current = nil
        clear()
        limitsTicket = UUID()
        limits = nil
    }

    private func clear() {
        epoch = UUID()
        entries = []
        draft = ""
        conversationID = nil
        historyTicket = UUID()
        history.retire()
        history = LiveLoad()
        historyBound = false
        announcement = nil
    }

    private func start(_ prompt: String) async {
        guard admitted, !isAnswering else { return }
        let selection = epoch
        let answer = UUID()
        entries.append(Entry(id: UUID(), mine: true, text: prompt))
        entries.append(Entry(id: answer, mine: false, text: "", state: .thinking, prompt: prompt))
        current = (answer, nil)
        let request = DinaAsk(prompt: prompt, conversationID: conversationID, isArabic: context.isArabic)
        let events = ask?(request) ?? api(streaming: true).dinaAnswer(context.scope, request)
        let task = Task { [weak self] in
            for await event in events {
                guard !Task.isCancelled, self?.admitted == true, self?.epoch == selection,
                      self?.current?.entry == answer else { return }
                self?.apply(event, to: answer)
            }
            // Closed without saying how it ended.
            if self?.admitted == true, self?.epoch == selection, self?.current?.entry == answer {
                self?.end(answer, .cutOff)
            }
        }
        self.task = task
        await task.value
        // An emptied chat means access was lost or the person moved on.
        if admitted, epoch == selection, !entries.isEmpty {
            await loadLimits()
        }
    }

    private func apply(_ event: DinaStreamEvent, to answer: UUID) {
        switch event {
        case let .started(run, conversation):
            guard current?.run == nil, conversationID == nil || conversationID == conversation else {
                end(answer, .cutOff)
                return
            }
            current = (answer, run)
            conversationID = conversation
        case let .text(text):
            guard current?.run != nil else { end(answer, .cutOff); return }
            guard let index = entries.firstIndex(where: { $0.id == answer }) else { return }
            entries[index].text += text
            entries[index].state = .answering
        case let .ended(ending):
            end(answer, ending)
        }
    }

    private func end(_ answer: UUID, _ ending: DinaEnding) {
        current = nil
        let isEmpty = entries.first { $0.id == answer }?.text.isEmpty != false
        switch ending {
        case .complete: finish(answer, isEmpty ? .cutOff : .complete)
        case .stopped: finish(answer, .stopped(serverUnsure: false))
        case .cutOff: finish(answer, .cutOff)
        case let .refused(message): giveBack(answer, .refused(message))
        case let .overLimit(message): giveBack(answer, .overLimit(message))
        case let .failed(problem):
            finish(answer, .failed(problem))
            note(problem)
        }
    }

    /// Nothing was answered, so the message goes back to the box to be changed or kept for later.
    private func giveBack(_ answer: UUID, _ state: AnswerState) {
        if draft.isEmpty, let entry = entries.first(where: { $0.id == answer }), entry.text.isEmpty {
            draft = entry.prompt ?? ""
        }
        finish(answer, state)
    }

    private func finish(_ answer: UUID, _ state: AnswerState) {
        guard let index = entries.firstIndex(where: { $0.id == answer }) else { return }
        entries[index].state = state
        let text = copy.note(state) ?? copy("announce.complete")
        announcement = Announcement(id: UUID(), text: text)
    }

    private func note(_ problem: APIProblem) {
        guard [.signedOut, .denied, .updateRequired, .notAvailable].contains(problem.kind) else { return }
        forget()
        accessLost(problem)
        context.report(problem)
    }
}

extension DinaChatModel {
    func loadLimits() async {
        guard admitted else { return }
        let ticket = UUID()
        limitsTicket = ticket
        let result = await api().dinaLimits(context.scope)
        guard admitted, limitsTicket == ticket, !Task.isCancelled else { return }
        switch result {
        case let .success(value): limits = value
        case let .failure(problem):
            // A count that may be out of date is not shown.
            limits = nil
            // Only the owner and HR may see usage, so a refusal just leaves it out.
            if problem.kind != .denied {
                note(problem)
            }
        }
    }

    func reloadHistory() async {
        guard admitted, let id = conversationID else { return }
        let history = history
        let ticket = UUID()
        historyTicket = ticket
        let selection = epoch
        let api = api()
        var bounded = false
        let problem = await history.load { [context] in
            let result = await api.dinaConversation(context.scope, id: id)
            if case let .success(value) = result { bounded = value.reachedServerBound }
            return result.map(\.messages)
        }
        guard admitted, !Task.isCancelled, historyTicket == ticket, epoch == selection,
              conversationID == id, self.history === history
        else {
            return
        }
        if let problem {
            note(problem)
        } else if entries.isEmpty, let messages = history.value {
            historyBound = bounded
            entries = messages.map { Entry(id: $0.id, mine: $0.author == .person, text: $0.text) }
        }
    }
}
