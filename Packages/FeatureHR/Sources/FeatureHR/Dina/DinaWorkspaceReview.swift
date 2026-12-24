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
        let fixture = DinaWorkspaceFixture(
            language: language,
            scenario: scenario,
            expectedScope: scope,
            titleSuffix: nil
        )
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
    let expectedScope: SessionScope
    let titleSuffix: String?
    let conversationID = UUID()
    let messageID = UUID()
    let artifactID = UUID()
    let approvalID = UUID()

    private var conversation: DinaThreadSummary {
        let title = localized("Sample chat", "محادثة تجريبية")
        return DinaThreadSummary(
            id: conversationID, title: titleSuffix.map { title + " / " + $0 } ?? title
        )
    }

    func history(_ admission: DinaReadAdmission) async throws -> DinaFixtureReceipt<[DinaThreadSummary]> {
        try requireAvailable(admission, grant: admission.grants.history)
        return DinaFixtureReceipt(admission: admission, value: scenario == .emptyWindow ? [] : [conversation])
    }

    func thread(id: UUID, _ admission: DinaReadAdmission) async throws -> DinaFixtureReceipt<DinaThreadSnapshot> {
        try requireAvailable(admission, grant: admission.grants.history)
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
        try requireAvailable(admission, grant: admission.grants.artifacts)
        let entry = DinaArtifactMetadata(
            id: artifactID, name: localized("Sample leave file", "ملف إجازة تجريبي"),
            mediaKind: "file", reportedState: nil
        )
        return DinaFixtureReceipt(admission: admission, value: scenario == .emptyWindow ? [] : [entry])
    }

    func approvalRecords(_ admission: DinaReadAdmission) async throws -> DinaFixtureReceipt<[DinaApprovalRecord]> {
        try requireAvailable(admission, grant: admission.grants.approvalRecords)
        let entry = DinaApprovalRecord(
            id: approvalID,
            title: localized("Sample review record", "سجل مراجعة تجريبي"),
            reportedStatus: nil
        )
        return DinaFixtureReceipt(admission: admission, value: scenario == .emptyWindow ? [] : [entry])
    }

    private func requireAvailable(_ admission: DinaReadAdmission, grant: DinaReadGrant) throws {
        guard admission.scope == expectedScope, grant == .granted,
              scenario == .received || scenario == .emptyWindow
        else { throw DinaFixtureError.unavailable }
    }

    private func localized(_ english: String, _ arabic: String) -> String {
        language == .arabic ? arabic : english
    }
}

/// Creates a review-only model for the exact synthetic management space identity.
/// The caller still has to provide the independently admitted scope, grants and route epoch.
public extension DinaWorkspaceModel {
    static func reviewFixture(
        authorization: any SessionAuthorizationProviding,
        scope: SessionScope,
        language: FiveAppLanguage,
        scenario: DinaWorkspaceReviewScenario = .received
    ) -> DinaWorkspaceModel? {
        guard let variant = ["management", "linked", "limited"].first(where: { variant in
            scope.userID == "sample-space-user-\(variant)"
                && scope.sessionID == "sample-space-session-\(variant)"
                && scope.organizationID == "sample-space-org-\(variant)"
                && scope.personID == "sample-space-person-\(variant)"
        }) else { return nil }
        let suffix = switch variant {
        case "management": ("Management", "الإدارة")
        case "linked": ("Linked", "مرتبط")
        default: ("Management and limited workspace", "الإدارة ومساحة عمل محدودة")
        }
        let fixture = DinaWorkspaceFixture(
            language: language, scenario: scenario, expectedScope: scope,
            titleSuffix: language == .arabic ? suffix.1 : suffix.0
        )
        return DinaWorkspaceModel(authorization: authorization, fixture: fixture)
    }
}
#endif
