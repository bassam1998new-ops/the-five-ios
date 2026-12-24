#if DEBUG
import CoreAuth
import DesignSystem
import Foundation
import SwiftUI

public enum DinaWorkspaceReviewScenario: Equatable, Sendable {
    case received
    case emptyWindow
    case denied
    case unavailable
    case unknown
}

/// Explicit Debug fixture entry. Not reachable from the live router or a server grant.
@MainActor
public struct DinaWorkspaceReview: View {
    @State private var model: DinaWorkspaceModel
    private let language: FiveAppLanguage

    public init(language: FiveAppLanguage, scenario: DinaWorkspaceReviewScenario = .received) {
        self.language = language
        let scope = SessionScope(
            userID: "sample-dina-user", sessionID: "sample-dina-session",
            organizationID: "sample-dina-workspace", personID: "sample-dina-person",
            generation: UUID()
        )
        let authorization = DinaReviewAuthorization(scope)
        let fixture = DinaWorkspaceFixture(language: language, scenario: scenario)
        let model = DinaWorkspaceModel(authorization: authorization, fixture: fixture)
        let grant: DinaReadGrant = switch scenario {
        case .denied: .denied
        case .unknown: .unknown
        default: .granted
        }
        model.setAccess(DinaReadAdmission(
            scope: scope,
            authorityRevision: UUID(),
            navigationEpoch: UUID(),
            grants: DinaReadGrants(history: grant, artifacts: grant, approvalRecords: grant)
        ))
        _model = State(initialValue: model)
    }

    public var body: some View {
        DinaWorkspaceView(model: model, language: language)
    }
}

/// Never issues credentials. Scope checks for this review are wholly in-process.
private actor DinaReviewAuthorization: SessionAuthorizationProviding {
    private var scope: SessionScope?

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
            scope = nil
        }
    }
}

private struct DinaWorkspaceFixture: DinaFixtureReading {
    let language: FiveAppLanguage
    let scenario: DinaWorkspaceReviewScenario
    let conversationID = UUID()
    let messageID = UUID()
    let artifactID = UUID()
    let approvalID = UUID()

    private var conversation: DinaThreadSummary {
        DinaThreadSummary(id: conversationID, title: localized("Sample chat", "محادثة تجريبية"))
    }

    func history(_ admission: DinaReadAdmission) async throws -> DinaFixtureReceipt<[DinaThreadSummary]> {
        try requireAvailable()
        return DinaFixtureReceipt(admission: admission, value: scenario == .emptyWindow ? [] : [conversation])
    }

    func thread(id: UUID, _ admission: DinaReadAdmission) async throws -> DinaFixtureReceipt<DinaThreadSnapshot> {
        try requireAvailable()
        guard id == conversationID, scenario != .emptyWindow else { throw DinaFixtureError.mismatchedThread }
        // A user-authored fixture marker only. No fabricated assistant response or execution receipt.
        let marker = DinaTranscriptMessage(
            id: messageID, role: .user,
            text: localized(
                "Sample saved message. No live request was sent.",
                "رسالة تجريبية محفوظة. لم يُرسل أي طلب فعلي."
            )
        )
        return DinaFixtureReceipt(
            admission: admission,
            value: DinaThreadSnapshot(conversation: conversation, messages: [marker])
        )
    }

    func artifacts(_ admission: DinaReadAdmission) async throws -> DinaFixtureReceipt<[DinaArtifactMetadata]> {
        try requireAvailable()
        let entry = DinaArtifactMetadata(
            id: artifactID, name: localized("Sample leave file", "ملف إجازة تجريبي"),
            mediaKind: "file", reportedState: nil
        )
        return DinaFixtureReceipt(admission: admission, value: scenario == .emptyWindow ? [] : [entry])
    }

    func approvalRecords(_ admission: DinaReadAdmission) async throws -> DinaFixtureReceipt<[DinaApprovalRecord]> {
        try requireAvailable()
        let entry = DinaApprovalRecord(
            id: approvalID,
            title: localized("Sample review record", "سجل مراجعة تجريبي"),
            reportedStatus: nil
        )
        return DinaFixtureReceipt(admission: admission, value: scenario == .emptyWindow ? [] : [entry])
    }

    private func requireAvailable() throws {
        guard scenario == .received || scenario == .emptyWindow else { throw DinaFixtureError.unavailable }
    }

    private func localized(_ english: String, _ arabic: String) -> String {
        language == .arabic ? arabic : english
    }
}
#endif
