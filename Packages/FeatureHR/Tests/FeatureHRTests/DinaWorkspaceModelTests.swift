#if DEBUG
import CoreAuth
@testable import FeatureHR
import Foundation
import Testing

@MainActor
struct DinaWorkspaceModelTests {
    @Test func missingAndDeniedGrantsNeverRead() async {
        let context = DinaTestContext()
        let model = context.model()
        await model.loadHistory()
        #expect(model.history == .idle)
        model.setAccess(context.admission(grants: .unknown))
        await model.loadHistory()
        await model.loadArtifacts()
        await model.loadApprovalRecords()
        #expect(model.history == .unavailable)
        #expect(model.artifacts == .unavailable)
        #expect(model.approvals == .unavailable)
        model.setAccess(context.admission(grants: DinaReadGrants(
            history: .denied, artifacts: .denied, approvalRecords: .denied
        )))
        await model.loadHistory()
        await model.loadArtifacts()
        await model.loadApprovalRecords()
        #expect(model.history == .denied)
        #expect(model.artifacts == .denied)
        #expect(model.approvals == .denied)
        let calls = await context.source.count
        #expect(calls == 0)
    }

    @Test func sectionAdmissionFiltersDeniedAndUnknownAndResetsAfterRevision() async {
        let context = DinaTestContext()
        let model = context.model()
        #expect(model.admittedSections.isEmpty)
        model.setAccess(context.admission(grants: DinaReadGrants(
            history: .granted, artifacts: .granted, approvalRecords: .denied
        )))
        #expect(model.admittedSections == [.chat, .files])
        await model.loadHistory()
        await model.loadArtifacts()
        await model.loadApprovalRecords()
        #expect(model.approvals == .denied)
        let calls = await context.source.count
        #expect(calls == 2)
        let revision = model.accessRevision
        model.setAccess(context.admission(grants: DinaReadGrants(
            history: .denied, artifacts: .unknown, approvalRecords: .granted
        )))
        #expect(model.accessRevision != revision)
        #expect(model.admittedSections == [.approvals])
        #expect(model.history == .idle)
        #expect(model.artifacts == .idle)
        model.setAccess(context.admission(grants: DinaReadGrants(
            history: .denied, artifacts: .denied, approvalRecords: .denied
        )))
        #expect(model.admittedSections.isEmpty)
        #expect(model.allSectionsDenied)
        model.setAccess(nil)
        #expect(model.admittedSections.isEmpty)
        #expect(!model.allSectionsDenied)
    }

    @Test func productionModelCannotReadWithAmbientGrant() async {
        let context = DinaTestContext()
        let model = DinaWorkspaceModel(authorization: context.authorization)
        model.setAccess(context.admission())
        await model.loadHistory()
        await model.loadArtifacts()
        await model.loadApprovalRecords()
        #expect(!model.isFixture)
        #expect(model.history == .unavailable)
        #expect(model.artifacts == .unavailable)
        #expect(model.approvals == .unavailable)
        model.setDraft("not sent")
        #expect(model.draft.isEmpty)
    }

    @Test func boundedEmptyWindowIsReceivedNotACompleteZero() async {
        let context = DinaTestContext()
        await context.source.makeEmpty()
        let model = context.model()
        model.setAccess(context.admission())
        await model.loadHistory()
        await model.loadArtifacts()
        await model.loadApprovalRecords()
        #expect(model.history == .received([]))
        #expect(model.artifacts == .received([]))
        #expect(model.approvals == .received([]))
    }

    @Test func threadOnlyOpensAnAdmittedReceivedIDAndRejectsWrongResponse() async {
        let context = DinaTestContext()
        let model = context.model()
        model.setAccess(context.admission())
        await model.openThread(UUID())
        #expect(model.selectedThreadID == nil)
        await model.loadHistory()
        let received = context.entry.id
        await model.openThread(UUID())
        #expect(model.selectedThreadID == nil)
        await model.openThread(received)
        #expect(model.thread == .received(DinaThreadSnapshot(conversation: context.entry, messages: [])))
        model.setSearch("missing")
        #expect(model.visibleHistory.isEmpty)
        await context.source.wrongThreadResponse()
        await model.openThread(received)
        #expect(model.thread == .unavailable)
    }

    @Test func sameScopeNewAuthorityRevisionRetiresAllPreviouslyReadDataAndDraft() async {
        let context = DinaTestContext()
        let model = context.model()
        let access = context.admission()
        model.setAccess(access)
        await model.loadHistory()
        await model.loadArtifacts()
        await model.loadApprovalRecords()
        await model.openThread(context.entry.id)
        model.setDraft("sample draft")
        model.setSearch("sample")
        let revision = model.accessRevision
        model.setAccess(DinaReadAdmission(
            scope: access.scope, authorityRevision: UUID(),
            navigationEpoch: access.navigationEpoch, grants: access.grants
        ))
        #expect(model.accessRevision != revision)
        #expect(model.history == .idle)
        #expect(model.thread == .idle)
        #expect(model.artifacts == .idle)
        #expect(model.approvals == .idle)
        #expect(model.selectedThreadID == nil)
        #expect(model.draft.isEmpty)
        #expect(model.searchText.isEmpty)
    }

    @Test func staleHistoryResponseCannotRepopulateAfterNavigationRetiresAdmission() async {
        let context = DinaTestContext()
        let model = context.model()
        let old = context.admission()
        model.setAccess(old)
        await context.source.pauseNextHistory()
        let pending = Task { await model.loadHistory() }
        let paused = await context.source.waitUntilPaused()
        #expect(paused, "Fixture read must actually reach the suspension")
        guard paused else {
            await context.source.releaseHistory()
            pending.cancel()
            return
        }
        model.setAccess(DinaReadAdmission(
            scope: old.scope, authorityRevision: old.authorityRevision,
            navigationEpoch: UUID(), grants: old.grants
        ))
        await context.source.releaseHistory()
        await pending.value
        #expect(model.history == .idle)
        #expect(model.selectedThreadID == nil)
    }

    @Test func responseWithForeignAdmissionIsNeverDisplayed() async {
        let context = DinaTestContext()
        let model = context.model()
        let access = context.admission()
        model.setAccess(access)
        await context.source.useForeignAdmission(DinaReadAdmission(
            scope: SessionScope(
                userID: "sample-other", sessionID: "sample-other-session",
                organizationID: "sample-other-org", personID: "sample-other-person",
                generation: UUID()
            ),
            authorityRevision: access.authorityRevision,
            navigationEpoch: access.navigationEpoch,
            grants: access.grants
        ))
        await model.loadHistory()
        #expect(model.history == .unavailable)
        #expect(model.visibleHistory.isEmpty)
    }

    @Test func separateAccountCannotReceiveRetiredAccountsPendingHistory() async {
        let context = DinaTestContext()
        let model = context.model()
        model.setAccess(context.admission())
        await context.source.pauseNextHistory()
        let pending = Task { await model.loadHistory() }
        let paused = await context.source.waitUntilPaused()
        #expect(paused)
        guard paused else {
            await context.source.releaseHistory()
            pending.cancel()
            return
        }
        let other = SessionScope(
            userID: "sample-user-b", sessionID: "sample-session-b",
            organizationID: "sample-org-b", personID: "sample-person-b", generation: UUID()
        )
        await context.authorization.admit(other)
        model.setAccess(DinaReadAdmission(
            scope: other, authorityRevision: UUID(), navigationEpoch: UUID(),
            grants: .unknown
        ))
        await context.source.releaseHistory()
        await pending.value
        #expect(model.history == .idle)
        await model.loadHistory()
        #expect(model.history == .unavailable)
        #expect(model.visibleHistory.isEmpty)
    }

    @Test func reviewCopyCoversEveryEnglishAndArabicLabel() {
        for label in DinaWorkspaceLabel.allCases {
            #expect(!label.text(.english).isEmpty)
            #expect(label.text(.arabic).unicodeScalars.contains { (0x0600 ... 0x06FF).contains($0.value) })
        }
    }

    @Test func authorizationRevocationDuringReadClearsEveryChannel() async {
        let context = DinaTestContext()
        let model = context.model()
        model.setAccess(context.admission())
        await model.loadArtifacts()
        model.setDraft("sample draft")
        await context.source.pauseNextHistory()
        let pending = Task { await model.loadHistory() }
        let paused = await context.source.waitUntilPaused()
        #expect(paused, "Fixture read must actually reach the suspension")
        guard paused else {
            await context.source.releaseHistory()
            pending.cancel()
            return
        }
        await context.authorization.revoke()
        await context.source.releaseHistory()
        await pending.value
        #expect(model.history == .idle)
        #expect(model.artifacts == .idle)
        #expect(model.draft.isEmpty)
    }
}

private struct DinaTestContext {
    let scope: SessionScope
    let entry: DinaThreadSummary
    let authorization: DinaTestAuthorization
    let source: DinaTestSource

    init() {
        let scope = SessionScope(
            userID: "sample-user", sessionID: "sample-session",
            organizationID: "sample-org", personID: "sample-person", generation: UUID()
        )
        let entry = DinaThreadSummary(id: UUID(), title: "Sample")
        self.scope = scope
        self.entry = entry
        authorization = DinaTestAuthorization(scope)
        source = DinaTestSource(entry)
    }

    @MainActor
    func model() -> DinaWorkspaceModel {
        DinaWorkspaceModel(authorization: authorization, fixture: source)
    }

    func admission(grants: DinaReadGrants = DinaReadGrants(
        history: .granted, artifacts: .granted, approvalRecords: .granted
    )) -> DinaReadAdmission {
        DinaReadAdmission(
            scope: scope, authorityRevision: UUID(), navigationEpoch: UUID(), grants: grants
        )
    }
}

actor DinaTestAuthorization: SessionAuthorizationProviding {
    var scope: SessionScope?

    init(_ scope: SessionScope) {
        self.scope = scope
    }

    func authorizedCredential(for _: SessionScope) async throws -> SessionCredential {
        throw SessionError.unavailable
    }

    func refreshCredential(after _: SessionCredential) async throws -> SessionCredential {
        throw SessionError.unavailable
    }

    func isCurrent(_ candidate: SessionScope) async -> Bool {
        scope == candidate
    }

    func rejectCredential(_ rejected: SessionCredential) async {
        if scope == rejected.scope {
            revoke()
        }
    }

    func admit(_ next: SessionScope) {
        scope = next
    }

    func revoke() {
        scope = nil
    }
}

private actor DinaTestSource: DinaFixtureReading {
    let entry: DinaThreadSummary
    private(set) var count = 0
    private var empty = false
    private var wrongThread = false
    private var foreign: DinaReadAdmission?
    private var pauseHistory = false
    private var paused: CheckedContinuation<Void, Never>?

    init(_ entry: DinaThreadSummary) {
        self.entry = entry
    }

    func makeEmpty() {
        empty = true
    }

    func wrongThreadResponse() {
        wrongThread = true
    }

    func useForeignAdmission(_ admission: DinaReadAdmission) {
        foreign = admission
    }

    func pauseNextHistory() {
        pauseHistory = true
    }

    func waitUntilPaused() async -> Bool {
        for _ in 0 ..< 100 {
            if paused != nil {
                return true
            }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return false
    }

    func releaseHistory() {
        pauseHistory = false
        paused?.resume()
        paused = nil
    }

    func history(_ admission: DinaReadAdmission) async throws -> DinaFixtureReceipt<[DinaThreadSummary]> {
        count += 1
        if pauseHistory {
            pauseHistory = false
            await withCheckedContinuation { continuation in
                paused = continuation
            }
        }
        return DinaFixtureReceipt(admission: foreign ?? admission, value: empty ? [] : [entry])
    }

    func thread(id: UUID, _ admission: DinaReadAdmission) async throws -> DinaFixtureReceipt<DinaThreadSnapshot> {
        count += 1
        let conversation = wrongThread ? DinaThreadSummary(id: UUID(), title: "Wrong") : entry
        return DinaFixtureReceipt(
            admission: admission, value: DinaThreadSnapshot(conversation: conversation, messages: [])
        )
    }

    func artifacts(_ admission: DinaReadAdmission) async throws -> DinaFixtureReceipt<[DinaArtifactMetadata]> {
        count += 1
        let item = DinaArtifactMetadata(id: UUID(), name: "Sample file", mediaKind: "file", reportedState: nil)
        return DinaFixtureReceipt(admission: admission, value: empty ? [] : [item])
    }

    func approvalRecords(_ admission: DinaReadAdmission) async throws -> DinaFixtureReceipt<[DinaApprovalRecord]> {
        count += 1
        let item = DinaApprovalRecord(id: UUID(), title: "Sample review", reportedStatus: nil)
        return DinaFixtureReceipt(admission: admission, value: empty ? [] : [item])
    }
}
#endif
