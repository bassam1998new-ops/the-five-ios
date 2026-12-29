import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Dina native presentation")
struct DinaPresentationTests {
    @Test func actualScrollDistanceStopsFollowingButStreamGrowthAndKeyboardDoNot() {
        var follow = DinaScrollFollow()
        follow.observe(.init(top: -500, height: 1000, viewport: 500))
        #expect(follow.followsLatest && !follow.showsJump)

        // A new token increases content height, and the keyboard changes the viewport.
        follow.observe(.init(top: -500, height: 1200, viewport: 500))
        #expect(follow.followsLatest)
        follow.observe(.init(top: -700, height: 1200, viewport: 300))
        #expect(follow.followsLatest)

        // A real move away from the bottom is distinct from either of those changes.
        follow.manualScroll()
        follow.observe(.init(top: -400, height: 1200, viewport: 300))
        follow.endManualScroll()
        #expect(!follow.followsLatest && follow.showsJump)
        follow.observe(.init(top: -400, height: 1300, viewport: 300))
        #expect(!follow.followsLatest && follow.showsJump)

        follow.jump()
        #expect(follow.followsLatest && !follow.showsJump)
        follow.observe(.init(top: -1000, height: 1300, viewport: 300))
        #expect(follow.followsLatest)
        follow.manualScroll()
        follow.endManualScroll()
        #expect(follow.followsLatest)
        follow.reset()
        #expect(follow.reading == nil && follow.followsLatest)
    }

    @Test func transcriptKeepsRichStructureWithoutTreatingContentAsCardsOrCommands() {
        let lines = DinaText.richLines("""
        ## Summary

        **Ready**
        - One item
        2. Another item
        > A note
        ```text
        line with [not a link](http://example.invalid)
        ```
        ![image](https://example.invalid/track.png)
        """)
        #expect(lines.map(\.kind) == [
            .heading, .space, .paragraph, .list("•"), .list("2."), .quote, .code, .paragraph,
        ])
        #expect(lines[0].text == "Summary")
        #expect(lines[6].text == "line with [not a link](http://example.invalid)")
        #expect(DinaText.sanitized(lines[7].text) == "image")
        #expect(DinaText.richLines("").isEmpty)
        #expect(DinaText.richLines("```\nunfinished").map(\.kind) == [.code])
    }

    @Test func generalStarterSendsOnlyWhenExplicitAndNeverOverwritesATypedDraft() async throws {
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: ["dina"]))
        let context = try await owner.context(features: [.dina])
        let model = DinaChatModel(context: context)
        await model.loadLimits()
        model.draft = "My own unfinished question"
        #expect(!model.canChooseStarter)
        await model.chooseStarter(.message)
        #expect(model.draft == "My own unfinished question")
        #expect(await owner.server.requests.filter { $0.hasSuffix("/dina/stream") }.isEmpty)

        model.draft = ""
        #expect(model.canChooseStarter)
        await model.chooseStarter(.message)
        #expect(model.entries.filter(\.mine).map(\.text) == [
            model.copy(DinaStarter.message.promptKey),
        ])
        #expect(model.entries.last?.state == .complete)
        #expect(!model.canChooseStarter)
        await model.chooseStarter(.topic)
        #expect(await owner.server.requests.filter { $0.hasSuffix("/dina/stream") }.count == 1)
    }

    @Test func copyRequiresTheExactCurrentFinishedOrStoppedAnswerAndItsAdmittedLease() async throws {
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: ["dina"]))
        let context = try await owner.context(features: [.dina])
        let script = DinaTestScript()
        let hub = DinaModel(context: context, ask: script.ask)
        await hub.load()
        let saved = try #require(hub.conversations.value?.first)
        await hub.chat.open(saved.id)
        let mineCandidate = hub.chat.entries.first { $0.mine }
        let mine = try #require(mineCandidate)
        let answer = try #require(hub.chat.entries.first { !$0.mine })
        #expect(hub.chat.copyableText(mine) == nil)
        #expect(hub.chat.copyableText(answer) == answer.text)
        var altered = answer
        altered.text += " changed"
        #expect(hub.chat.copyableText(altered) == nil)

        await hub.chat.startNew()
        #expect(hub.chat.copyableText(answer) == nil)
        hub.chat.draft = "The next question"
        let sending = Task { await hub.chat.send() }
        defer {
            script.close()
            sending.cancel()
        }
        await dinaTestEventually { !script.asks.isEmpty }
        script.send(.started(runID: UUID(), conversationID: UUID()), .text("Partial answer"))
        await dinaTestEventually { hub.chat.entries.last?.state == .answering }
        let live = try #require(hub.chat.entries.last)
        #expect(hub.chat.copyableText(live) == nil)
        script.send(.ended(.stopped))
        script.close()
        await sending.value
        let stopped = try #require(hub.chat.entries.last)
        #expect(stopped.state == .stopped(serverUnsure: false))
        #expect(hub.chat.copyableText(stopped) == stopped.text)
        #expect(hub.chat.copyableText(live) == nil)

        await owner.server.failNext("/v1/dina/limits", .refused(status: 501, code: "not_available"))
        await hub.chat.loadLimits()
        #expect(context.isCurrent() && hub.retirementProblem?.kind == .notAvailable)
        #expect(hub.chat.copyableText(stopped) == nil)
    }

    @Test func localUnavailableDinaSynchronouslyRetiresAlreadyOpenAndHeldFilePreviews() async throws {
        let owner = try await SignedIn(.owner, server: PreviewServer(enabling: ["dina"]))
        let context = try await owner.context(features: [.dina])
        let hub = DinaModel(context: context)
        await hub.load()
        let files = hub.files
        await files.load()
        let readyCandidate = files.files.value?.first { $0.canPreview }
        let ready = try #require(readyCandidate)
        await files.open(ready)
        let previousURL = try #require(files.previewURL)
        #expect(FileManager.default.fileExists(atPath: previousURL.path))

        let hold = PreviewResponseHold()
        await owner.server.failNext("/preview-storage/", .held(hold))
        let running = Task { await files.open(ready) }
        defer { running.cancel() }
        let arrived = await hold.waitForArrival()
        #expect(arrived && files.openingID == ready.id)
        // Deliberately do not retire the parent route/session: this is Dina's local refusal.
        await owner.server.failNext("/v1/dina/limits", .refused(status: 501, code: "not_available"))
        await hub.chat.loadLimits()
        #expect(context.isCurrent() && hub.isRetired && hub.retirementProblem?.kind == .notAvailable)
        #expect(files.isRetired && files.files.value == nil && files.files.problem?.kind == .notAvailable)
        #expect(files.previewURL == nil && files.openingID == nil)
        #expect(!FileManager.default.fileExists(atPath: previousURL.path))

        await hold.release()
        await running.value
        #expect(files.previewURL == nil && files.files.value == nil && files.openingID == nil)
        #expect(!FileManager.default.fileExists(atPath: previousURL.path))
        let before = await owner.server.requests
        await files.open(ready)
        await files.load()
        #expect(await owner.server.requests == before)
    }
}
