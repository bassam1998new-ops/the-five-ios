import CoreAuth
import Foundation

/// Each permission is supplied separately by the admitted scope, never inferred from a tab or role.
public enum DinaReadGrant: Equatable, Sendable {
    case unknown
    case denied
    case granted
}

public struct DinaReadGrants: Equatable, Sendable {
    public let history: DinaReadGrant
    public let artifacts: DinaReadGrant
    public let approvalRecords: DinaReadGrant

    public init(history: DinaReadGrant, artifacts: DinaReadGrant, approvalRecords: DinaReadGrant) {
        self.history = history
        self.artifacts = artifacts
        self.approvalRecords = approvalRecords
    }

    public static let unknown = Self(history: .unknown, artifacts: .unknown, approvalRecords: .unknown)
}

/// A credential-free binding to the shell's exact authority and navigation epoch.
public struct DinaReadAdmission: Equatable, Sendable {
    public let scope: SessionScope
    public let authorityRevision: UUID
    public let navigationEpoch: UUID
    public let grants: DinaReadGrants

    public init(scope: SessionScope, authorityRevision: UUID, navigationEpoch: UUID, grants: DinaReadGrants) {
        self.scope = scope
        self.authorityRevision = authorityRevision
        self.navigationEpoch = navigationEpoch
        self.grants = grants
    }
}

/// The current generated history/artifact endpoints return limited windows, not authoritative totals.
public enum DinaReadState<Value: Equatable & Sendable>: Equatable, Sendable {
    case idle
    case loading
    case received(Value)
    case denied
    case unavailable
}

public struct DinaThreadSummary: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let title: String

    public init(id: UUID, title: String) {
        self.id = id
        self.title = title
    }
}

public enum DinaTranscriptRole: Equatable, Sendable {
    case user
    case assistant
}

/// Only user-visible messages; system/tool content cannot be rendered by this projection.
public struct DinaTranscriptMessage: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let role: DinaTranscriptRole
    public let text: String

    public init(id: UUID, role: DinaTranscriptRole, text: String) {
        self.id = id
        self.role = role
        self.text = text
    }
}

public struct DinaThreadSnapshot: Equatable, Sendable {
    public let conversation: DinaThreadSummary
    public let messages: [DinaTranscriptMessage]

    public init(conversation: DinaThreadSummary, messages: [DinaTranscriptMessage]) {
        self.conversation = conversation
        self.messages = messages
    }
}

/// Metadata only. The legacy response can default size/state; neither establishes readiness or access to bytes.
public struct DinaArtifactMetadata: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let name: String
    public let mediaKind: String
    public let reportedState: String?

    public init(id: UUID, name: String, mediaKind: String, reportedState: String?) {
        self.id = id
        self.name = name
        self.mediaKind = mediaKind
        self.reportedState = reportedState
    }
}

/// A read projection, not a decision, actionable approval, automation result or server receipt.
public struct DinaApprovalRecord: Equatable, Sendable, Identifiable {
    public let id: UUID
    public let title: String
    public let reportedStatus: String?

    public init(id: UUID, title: String, reportedStatus: String?) {
        self.id = id
        self.title = title
        self.reportedStatus = reportedStatus
    }
}

struct DinaFixtureReceipt<Value: Equatable & Sendable>: Sendable {
    let admission: DinaReadAdmission
    let value: Value
}

enum DinaFixtureError: Error {
    case unavailable
    case mismatchedThread
}

/// Only a Debug/test source may be supplied in this wave. No network client or provider send seam.
protocol DinaFixtureReading: Sendable {
    func history(_ admission: DinaReadAdmission) async throws -> DinaFixtureReceipt<[DinaThreadSummary]>
    func thread(id: UUID, _ admission: DinaReadAdmission) async throws -> DinaFixtureReceipt<DinaThreadSnapshot>
    func artifacts(_ admission: DinaReadAdmission) async throws -> DinaFixtureReceipt<[DinaArtifactMetadata]>
    func approvalRecords(_ admission: DinaReadAdmission) async throws -> DinaFixtureReceipt<[DinaApprovalRecord]>
}
