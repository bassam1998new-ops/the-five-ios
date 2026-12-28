import CoreAuth
import CoreContracts
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

@MainActor
@Suite("Management exact record and scope lifecycle")
struct ManagementEpicTests {
    private func context(
        _ me: SignedIn, _ retirement: HRFeatureRetirement,
        features: Set<HRServerFeature> = [], destinations: Set<HRSpaceDestination>,
        intents: ApprovalIntentStore? = nil
    ) async throws -> HRFeatureContext {
        let authority = try #require(await me.session.authority(for: me.scope))
        return HRFeatureContext(
            scope: me.scope, api: me.api, space: .management, organizationName: authority.organizationName,
            employeeID: authority.employeeID, destinations: destinations, features: features, language: .english,
            open: { _ in }, report: { _ in }, account: HRAccountActions(setLanguage: { _ in }, signOut: {}),
            authorityRevision: authority.revision, retirement: retirement, approvalIntentStore: intents
        )
    }

    @Test func managementLeaveBellAcceptsOnlyTheExactCanonicalRecord() {
        let id = UUID()
        let exact = "/leaves?request=\(id.uuidString.lowercased())"
        #expect(ManagementRequestRoute.leaveNotice(exact) == .teamLeave(id))
        for malformed in [
            "https://example.invalid" + exact, exact + "&request=\(UUID().uuidString)",
            exact + "#other", "/leave-mine?request=\(id.uuidString)",
            "/requests?request=\(id.uuidString)", "/leaves?request=not-a-uuid", "/leaves",
        ] {
            #expect(ManagementRequestRoute.leaveNotice(malformed) == nil)
        }
    }

    @Test func originalDecisionSurvivesTheOtherAdmittedEntryWithoutANewKey() async throws {
        let me = try await SignedIn(.owner)
        let lease = HRFeatureRetirement()
        let authority = try #require(await me.session.authority(for: me.scope))
        let store = ApprovalIntentStore(scope: me.scope, authorityRevision: authority.revision, space: .management)
        let inbox = try await ApprovalsModel(source: .inbox, context: context(
            me, lease, features: [.leave], destinations: [.management(.requests)], intents: store
        ))
        await inbox.reload()
        let id = try #require(inbox.load.value?.first { $0.number == "LV-A1F3C2" }).id
        await me.server.failNext("/decision", .answerLost)
        await inbox.decide(id, .approve)
        #expect(store.uncertainIDs == [id])
        let original = try #require(inbox.writes[id])
        lease.retire()
        #expect(inbox.load.value == nil)
        await original.retry()
        #expect(await me.server.writeKeys.count == 1, "a retired page cannot send")

        let team = try await ApprovalsModel(source: .teamLeave, context: context(
            me, HRFeatureRetirement(), features: [.leave], destinations: [.management(.leaves)], intents: store
        ))
        await team.reload()
        await team.decide(id, .reject, note: "Different action")
        #expect(await me.server.writeKeys.count == 1)
        #expect(team.recoverable.contains(id))
        await team.recover(id)
        let keys = await me.server.writeKeys
        #expect(keys.count == 2 && keys[0] == keys[1])
        #expect(team.notice == .decided(id, .approve))
        #expect(store.uncertainIDs.isEmpty)
    }

    @Test func sharedIntentScopeRetirementNeverAdmitsANewReplay() async throws {
        let me = try await SignedIn(.owner)
        let owner = ApprovalIntentStoreOwner()
        let original = owner.store(scope: me.scope, authorityRevision: 7, space: .management, isCurrent: true)
        let id = ApprovalItem.ID(kind: .leave, id: UUID())
        let draft = ApprovalIntent.decision(.init(verdict: .reject, note: "Synthetic reason"))
        let key = UUID()
        let first: Result<Bool, APIProblem> = await original.run(
            id, intent: draft, proposedKey: key, canStart: true,
            send: { _, _ in .failure(APIProblem(.outcomeUnknown)) }
        )
        #expect(first == .failure(APIProblem(.outcomeUnknown)))
        #expect(original.uncertainIDs == [id])
        let replacement = owner.store(scope: me.scope, authorityRevision: 8, space: .management, isCurrent: true)
        #expect(original.isRetired && original.uncertainIDs.isEmpty)
        #expect(replacement.uncertainIDs.isEmpty)
        let denied: Result<Bool, APIProblem> = await original.run(
            id,
            intent: draft,
            proposedKey: UUID(),
            canStart: true,
            send: { _, _ in
                Issue.record("Retired store sent")
                return .success(true)
            }
        )
        #expect(denied == .failure(APIProblem(.denied)))
    }

    @Test func selectedPastDayReadsOnlyItsEmployeeAndNeverWrites() async throws {
        let me = try await SignedIn(.owner, server: PreviewServer(enabling: ["attendance_team"]))
        let lease = HRFeatureRetirement()
        let context = try await context(
            me, lease, features: [.attendanceTeam], destinations: [.management(.attendance)]
        )
        let now = Date()
        let today = WorkplaceTime.day(of: now)
        let date = try #require(WorkplaceTime.day(today, adding: -1))
        let roster = try await me.api.teamPeople(me.scope).get()
        let employee = try #require(roster.first).id
        let model = SelectedTeamDayModel(context: context, employee: employee, selected: date, now: { now })
        await model.load()
        let selected = try #require(model.currentDay(on: today))
        #expect(selected.person.id == employee && selected.day == date)
        guard case let .reviewFact(fact) = model.eligibility.snapshot() else {
            Issue.record("The selected review fact did not arrive"); return
        }
        #expect(fact.employeeID == employee && !fact.reviewEligible)
        let tomorrow = try #require(WorkplaceTime.day(today, adding: 1))
        #expect(model.currentDay(on: tomorrow) == nil)
        #expect(model.eligibility.visibleSnapshot(on: tomorrow) != .reviewFact(fact))
        #expect(await me.server.writeKeys.isEmpty)
        let before = await me.server.requests.count
        lease.retire()
        await model.load()
        #expect(model.day.value == nil && model.eligibility.snapshot() == .retired)
        #expect(await me.server.requests.count == before)
    }

    @Test func retiredDirectoryCannotReadMoreOrReuseTheOldSelection() async throws {
        let me = try await SignedIn(.owner)
        let lease = HRFeatureRetirement()
        let context = try await context(me, lease, features: [.people], destinations: [.management(.people)])
        let model = PeopleModel(context: context, pageSize: 2)
        await model.load()
        #expect(model.directory.value?.items.count == 2 && model.hasMore)
        let before = await me.server.requests.count
        lease.retire()
        await model.loadMore()
        #expect(model.directory.value == nil && !model.hasMore)
        #expect(await me.server.requests.count == before)
    }

    @Test func websiteOnlyAccessAndRetiredOriginalDoNotGrantAccess() async throws {
        let me = try await SignedIn(.owner)
        let lease = HRFeatureRetirement()
        let context = try await context(me, lease, features: [.accessDecisions], destinations: [.management(.settings)])
        let model = AccessWaitingModel(context: context)
        await model.load()
        let held = try #require(model.waiting.value?.first { !$0.canDecideHere })
        await model.decide(held.id, approve: true)
        #expect(await me.server.writeKeys.isEmpty)
        let eligible = try #require(model.waiting.value?.first { $0.canDecideHere })
        await me.server.failNext("/decision", .answerLost)
        await model.decide(eligible.id, approve: false)
        let original = try #require(model.writes[eligible.id])
        lease.retire()
        await original.retry()
        #expect(model.waiting.value == nil)
        #expect(await me.server.writeKeys.count == 1)
    }
}
