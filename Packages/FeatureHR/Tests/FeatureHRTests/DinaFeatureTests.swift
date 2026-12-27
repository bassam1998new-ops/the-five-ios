import CoreContracts
import CoreNetwork
import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

/// Answers that the test writes one event at a time.
@MainActor
private final class Script {
    private(set) var asks: [DinaAsk] = []
    private var answer: AsyncStream<DinaStreamEvent>.Continuation?

    func ask(_ request: DinaAsk) -> AsyncStream<DinaStreamEvent> {
        asks.append(request)
        let (stream, continuation) = AsyncStream<DinaStreamEvent>.makeStream()
        answer = continuation
        return stream
    }

    func send(_ events: DinaStreamEvent...) {
        events.forEach { answer?.yield($0) }
    }

    func close() {
        answer?.finish()
    }
}

@MainActor
private func eventually(_ condition: () -> Bool) async {
    for _ in 0 ..< 1000 where !condition() {
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(2))
    }
    #expect(condition())
}

@MainActor
@Suite("Dina")
struct DinaFeatureTests {
    private final class Reports {
        var kinds: [APIProblem.Kind] = []
    }

    private func setup(reports: Reports? = nil) async throws -> (SignedIn, HRFeatureContext) {
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: ["dina"]))
        let context = try await owner.context(features: [.dina], report: { reports?.kinds.append($0.kind) })
        return (owner, context)
    }

    private func ask(_ chat: DinaChatModel, _ text: String) async {
        chat.draft = text
        await chat.send()
    }

    @Test func aRealAnswerIsAnnouncedOnceAndTheAllowanceComesFromTheServer() async throws {
        let (_, context) = try await setup()
        let model = DinaModel(context: context)
        await model.load()
        #expect(model.chat.limits?.dailyRemaining == 20)
        await ask(model.chat, "Hello")
        #expect(model.chat.entries.map(\.state) == [nil, .complete])
        #expect(model.chat.announcement?.text == "Dina's answer is ready.")
        #expect(model.chat.limits?.dailyRemaining == 19)
        #expect(model.chat.conversationID != nil && model.chat.draft.isEmpty)

        await model.load()
        #expect(model.conversations.value?.count == 2)
    }

    @Test func stopEndsTheAnswerHereAndOnTheServer() async throws {
        let (owner, context) = try await setup()
        let script = Script()
        let chat = DinaChatModel(context: context, ask: script.ask)
        chat.draft = "Long question"
        let sending = Task { await chat.send() }
        await eventually { !script.asks.isEmpty }
        #expect(chat.entries.last?.state == .thinking && !chat.canSend)
        script.send(.started(runID: UUID(), conversationID: UUID()), .text("Part"))
        await eventually { chat.entries.last?.state == .answering }

        await owner.server.failNext("/v1/dina/runs", .offline)
        await chat.stop()
        script.send(.text(" more"), .ended(.complete))
        script.close()
        await sending.value
        #expect(chat.entries.last?.text == "Part")
        #expect(chat.entries.last?.state == .stopped(serverUnsure: true))
        #expect(await owner.server.requests.contains { $0.hasSuffix("/cancel") })
    }

    @Test func aCutOffAnswerIsNeverShownAsFinishedAndIsOnlySentAgainByAsking() async throws {
        let (owner, context) = try await setup()
        let chat = DinaChatModel(context: context)
        await ask(chat, "[cut] tell me")
        #expect(chat.entries.last?.state == .cutOff)
        #expect(chat.entries.last?.text.isEmpty == false)

        await owner.server.failNext("/v1/dina/stream", .answerLost)
        await ask(chat, "Second")
        let last = try #require(chat.entries.last)
        #expect(last.state == .failed(APIProblem(.unreachable)) && chat.canSendAgain(last))
        var sent = await owner.server.requests.filter { $0.hasSuffix("/dina/stream") }.count
        #expect(sent == 2, "nothing was resent on its own")

        await chat.sendAgain(last)
        sent = await owner.server.requests.filter { $0.hasSuffix("/dina/stream") }.count
        #expect(sent == 3)
        #expect(chat.entries.filter(\.mine).map(\.text) == ["[cut] tell me", "Second", "Second"])
    }

    @Test func overTheLimitTheMessageIsKeptAndNothingMoreCanBeSent() async throws {
        let (owner, context) = try await setup()
        let chat = DinaChatModel(context: context)
        await owner.server.failNext("/v1/dina/stream", .refused(status: 429, code: "rate_limited"))
        await ask(chat, "Again please")
        #expect(chat.entries.last?.state == .overLimit("The sample server refused this."))
        #expect(chat.draft == "Again please")

        for number in 1 ... 20 {
            await ask(chat, "Question \(number)")
        }
        chat.draft = "One more"
        #expect(chat.limits?.isDailyLimitReached == true && !chat.canSend)
        let limits = try #require(chat.limits)
        #expect(chat.copy.allowance(limits) == ["You've used today's Dina messages. Try again tomorrow."])
    }

    @Test func losingAccessClearsEveryMessage() async throws {
        let reports = Reports()
        let (owner, context) = try await setup(reports: reports)
        let model = DinaModel(context: context)
        await model.load()
        let saved = try #require(model.conversations.value?.first)
        await model.chat.open(saved.id)
        #expect(model.chat.entries.map(\.mine) == [true, false])
        model.chat.draft = "private"

        await owner.server.setReach("ai", "none", for: .owner)
        await model.chat.send()
        #expect(model.chat.entries.isEmpty && model.chat.draft.isEmpty && model.chat.conversationID == nil)
        #expect(model.conversations.value == nil && model.chat.limits == nil)
        #expect(reports.kinds.contains(.denied))
    }

    @Test func aChatIsArchivedOnlyByTheServersReceiptAndAnUnkeyedLostAnswerIsNeverRepeated() async throws {
        let (owner, context) = try await setup()
        let model = DinaModel(context: context)
        await model.load()
        let saved = try #require(model.conversations.value?.first)
        let path = "/v1/dina/conversations/\(saved.id.uuidString.lowercased())"
        await owner.server.failNext(path, .offline)
        await model.delete(saved)
        #expect(!model.deletedOne && model.pendingArchive == nil)
        #expect(await owner.server.requests.filter { $0 == "DELETE \(path)" }.isEmpty)

        await owner.server.failNext(path, .answerLost, skipping: 1)
        await model.delete(saved)
        #expect(!model.deletedOne && model.pendingArchive == saved)
        #expect(!model.canOpen(saved))
        await model.checkArchive()
        #expect(!model.deletedOne && model.pendingArchive == nil)
        #expect(model.archiveNotice == model.copy("chat.archive.noLongerListed"))
        #expect(model.conversations.value?.isEmpty == true)
        #expect(await owner.server.requests.filter { $0 == "DELETE \(path)" }.count == 1)
    }

    @Test func aPositiveArchiveReceiptAndReadBackAreBothChecked() async throws {
        let (_, context) = try await setup()
        let model = DinaModel(context: context)
        await model.load()
        let saved = try #require(model.conversations.value?.first)
        await model.delete(saved)
        #expect(model.deletedOne && model.pendingArchive == nil && model.archiveNotice == nil)
        #expect(model.conversations.value?.isEmpty == true)
    }

    @Test func aLostMemoryAnswerIsCheckedWithoutSavingTwice() async throws {
        let (owner, context) = try await setup()
        let model = DinaMemoryModel(context: context)
        await model.load()
        model.draft = "Writes in Arabic"
        await owner.server.failNext("/v1/dina/memories", .answerLost)
        await model.add()
        #expect(model.notice == nil && model.addition.unconfirmedDraft == "Writes in Arabic" && !model.canAdd)
        await model.addition.retry()
        #expect(model.notice == "Memory added." && model.draft.isEmpty)
        #expect(model.memories.value?.filter { $0.text == "Writes in Arabic" }.count == 1)
        let keys = await owner.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)

        let company = try #require(model.memories.value?.first { $0.owner == .company })
        await model.forget(company)
        #expect(model.memories.value?.contains(company) == true, "company knowledge is not removed here")
        let mine = try #require(model.memories.value?.first { $0.text == "Writes in Arabic" })
        await model.forget(mine)
        #expect(model.notice == "Forgotten." && model.memories.value?.contains(mine) == false)
    }

    @Test func pauseIsOfferedOnlyWhereTheServerAllowsAndAnObservedPauseIsNotAReceipt() async throws {
        let (owner, context) = try await setup()
        let model = AutomationsModel(context: context)
        await model.load()
        let items = try #require(model.automations.value?.items)
        #expect(items.map { model.canPause($0) } == [true, false])

        await owner.server.failNext("/actions", .answerLost)
        await model.pause(.init(row: items[0]))
        #expect(model.done == nil && !model.canPause(items[0]) && model.pending?.row == items[0])
        await model.check()
        #expect(model.done == model.copy("automations.observedPaused") && model.pending == nil)
        #expect(model.automations.value?.items.map(\.canPause) == [false, false])
        #expect(await owner.server.writeKeys.count == 1)
    }

    @Test func aStillActiveExactAutomationMayCheckTheOriginalKeyButNotAChangedRow() async throws {
        let (owner, context) = try await setup()
        let model = AutomationsModel(context: context)
        await model.load()
        let row = try #require(model.automations.value?.items.first)
        await owner.server.failNext("/actions", .offline)
        await model.pause(.init(row: row))
        #expect(model.pending?.row == row && model.done == nil)
        await model.check()
        #expect(model.pending == nil && model.done?.contains("paused") == true)
        let keys = await owner.server.writeKeys
        #expect(keys.count == 2 && Set(keys).count == 1)
        #expect(!model.canPause(row))
    }

    @Test func retiringOneDinaRouteClearsEveryPrivateSurfaceAndBlocksLateWork() async throws {
        let (owner, original) = try await setup()
        let retirement = HRFeatureRetirement()
        let context = HRFeatureContext(
            scope: original.scope, api: original.api, space: .management, organizationName: original.organizationName,
            employeeID: original.employeeID, destinations: [.management(.dina), .management(.automations)],
            features: [.dina], language: .english, open: { _ in }, report: { _ in },
            account: original.account, retirement: retirement
        )
        let script = Script()
        let hub = DinaModel(context: context, ask: script.ask)
        let memories = DinaMemoryModel(context: context)
        let files = DinaFilesModel(context: context)
        let automations = AutomationsModel(context: context)
        await hub.load()
        await memories.load()
        await files.load()
        await automations.load()
        let chat = try #require(hub.conversations.value?.first)
        let memory = try #require(memories.memories.value?.first(where: { $0.owner == .personal }))
        let file = try #require(files.files.value?.first(where: \.canPreview))
        let automation = try #require(automations.automations.value?.items.first)
        await files.open(file)
        let temporary = try #require(files.previewURL)
        #expect(FileManager.default.fileExists(atPath: temporary.path))
        hub.chat.draft = "Private draft"
        let running = Task { await hub.chat.send() }
        defer {
            script.close()
            running.cancel()
        }
        await eventually { !script.asks.isEmpty }
        script.send(.started(runID: UUID(), conversationID: UUID()), .text("Private partial"))
        await eventually { hub.chat.entries.last?.state == .answering }
        memories.draft = "Private memory draft"
        let requests = await owner.server.requests
        retirement.retire()
        #expect(hub.isRetired && hub.chat.isRetired && hub.conversations.value == nil)
        #expect(hub.chat.entries.isEmpty && hub.chat.draft.isEmpty && hub.chat.limits == nil)
        #expect(memories.isRetired && memories.draft.isEmpty && memories.memories.value == nil)
        #expect(files.isRetired && files.files.value == nil && files.previewURL == nil)
        #expect(!FileManager.default.fileExists(atPath: temporary.path))
        #expect(automations.isRetired && automations.automations.value == nil)
        script.send(.text("Late private"), .ended(.complete))
        script.close()
        await running.value
        await hub.delete(chat)
        await hub.chat.send()
        await memories.forget(memory)
        await files.open(file)
        await automations.pause(.init(row: automation))
        #expect(await owner.server.requests == requests)
        #expect(hub.chat.entries.isEmpty && files.previewURL == nil)
    }

    @Test func aRefusedAllowanceHidesItAndKeepsTheChat() async throws {
        let reports = Reports()
        let (owner, context) = try await setup(reports: reports)
        await owner.server.setReach("settings", "none", for: .owner)
        let chat = DinaChatModel(context: context)
        await ask(chat, "Hello")
        await chat.loadLimits()
        #expect(chat.limits == nil && chat.entries.count == 2 && chat.entries.last?.state == .complete)
        #expect(reports.kinds.isEmpty)
    }
}

// MARK: File library and rendering regressions

extension DinaFeatureTests {
    @Test func filesSearchAndSortOnlyReturnedRecordsWithoutAnotherRequest() async throws {
        let (owner, context) = try await setup()
        let model = DinaFilesModel(context: context)
        await model.load()
        let files = try #require(model.files.value)
        #expect(files.count == 2)
        let readyFile = files.first(where: \.isReady)
        let ready = try #require(readyFile)
        let blocked = try #require(files.first { !$0.isReady })
        let requests = await owner.server.requests
        #expect(model.visible(files).map(\.id) == [ready.id, blocked.id])
        model.order = .oldest
        #expect(model.visible(files).map(\.id) == [blocked.id, ready.id])
        model.order = .name
        #expect(model.visible(files).map(\.id) == [ready.id, blocked.id])
        model.query = " HEADCOUNT "
        #expect(model.hasFilter && model.visible(files).map(\.id) == [ready.id])
        model.kind = .image
        #expect(model.visible(files).isEmpty)
        model.kind = .document
        #expect(model.visible(files).map(\.id) == [ready.id])
        model.clearFilter()
        #expect(!model.hasFilter && model.visible(files).count == 2)
        #expect(await owner.server.requests == requests)
        #expect(await owner.server.writeKeys.isEmpty)
    }

    @Test func blockedOrStaleFileCannotOpenAndRefreshRestoresOnlyTheCurrentList() async throws {
        let (owner, context) = try await setup()
        let model = DinaFilesModel(context: context)
        await model.load()
        let files = try #require(model.files.value)
        let readyFile = files.first(where: \.isReady)
        let ready = try #require(readyFile)
        let blocked = try #require(files.first { !$0.isReady })
        #expect(model.canOpen(ready) && !model.canOpen(blocked))
        let before = await owner.server.requests
        await model.open(blocked)
        #expect(model.previewURL == nil)
        #expect(await owner.server.requests == before)

        await owner.server.failNext("/v1/dina/artifacts", .offline)
        await model.load()
        #expect(model.files.value == files && model.files.problem != nil && !model.canOpen(ready))
        let staleRequests = await owner.server.requests
        await model.open(ready)
        #expect(model.previewURL == nil)
        #expect(await owner.server.requests == staleRequests)
        await model.load()
        #expect(model.files.problem == nil && model.canOpen(ready))
    }

    @Test func filePreviewIsTemporaryAndDeniedLinkClearsTheOldCatalog() async throws {
        let reports = Reports()
        let (owner, context) = try await setup(reports: reports)
        let model = DinaFilesModel(context: context)
        await model.load()
        let readyFile = model.files.value?.first(where: \.isReady)
        let ready = try #require(readyFile)
        await model.open(ready)
        let url = try #require(model.previewURL)
        #expect(FileManager.default.fileExists(atPath: url.path))
        model.previewURL = nil
        #expect(!FileManager.default.fileExists(atPath: url.path))

        model.query = "headcount"
        await owner.server.setReach("ai", "none", for: .owner)
        await model.open(ready)
        #expect(model.previewURL == nil && model.files.value == nil && !model.canOpen(ready))
        #expect(model.query.isEmpty && reports.kinds.contains(.denied))
    }

    @Test func anotherSignedInButDeniedPersonCannotReadTheOwnersFileCatalog() async throws {
        let (owner, ownerContext) = try await setup()
        let model = DinaFilesModel(context: ownerContext)
        await model.load()
        #expect(model.files.value?.isEmpty == false)
        let refused = try await SignedIn(.employee, server: owner.server)
        let reports = Reports()
        let context = try await refused.context(features: [.dina], report: { reports.kinds.append($0.kind) })
        let denied = DinaFilesModel(context: context)
        await denied.load()
        #expect(denied.files.value == nil && denied.previewURL == nil)
        #expect(reports.kinds.contains(.denied))
    }

    @Test func answerTextCanOnlyLinkToSecurePages() {
        let unsafe = "![seen](https://tracker.example.invalid/p.png) [run](javascript:alert(1)) "
            + "[old](http://example.invalid) [![x](http://a.invalid/x)](file:///etc) [ok](https://example.invalid)"
        #expect(DinaText.sanitized(unsafe) == "seen run old x [ok](https://example.invalid)")
        #expect(DinaText.isRightToLeft("**مرحبا** Mona") == true)
        #expect(DinaText.isRightToLeft("- Mona مرحبا") == false)
        #expect(DinaText.isRightToLeft("12 - 14") == nil)
    }

    @Test func bothLanguagesHaveEveryString() throws {
        let tail = "Sources/DesignSystem/Resources/Dina.xcstrings"
        var root = URL(fileURLWithPath: #filePath)
        var found: URL?
        while found == nil, root.pathComponents.count > 1 {
            root.deleteLastPathComponent()
            found = [tail, "DesignSystem/" + tail].map { root.appendingPathComponent($0) }
                .first { FileManager.default.fileExists(atPath: $0.path) }
        }
        let file = try #require(found)
        let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
        let strings = try #require(catalog?["strings"] as? [String: Any])
        #expect(strings.count > 80)
        for key in strings.keys {
            let english = FiveFeatureLocalization.text(key, language: .english, table: "Dina")
            let arabic = FiveFeatureLocalization.text(key, language: .arabic, table: "Dina")
            #expect(english != key && arabic != key && english != arabic, "\(key)")
            #expect(english.contains("%@") || !arabic.contains("%@"), "\(key)")
        }
    }
}
