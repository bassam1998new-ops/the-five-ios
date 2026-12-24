import CoreAuth

/// The pinned generated operations do not establish live subject authority or source truth.
/// Do not call a broader endpoint and then hide unauthorized data on the phone.
/// Only in-process test transports can currently supply management records.
public struct ManagementReadAPI: ManagementReadAPIProviding {
    public init() {}

    public func dashboard(scope: SessionScope) async -> ManagementReadResult<ManagementDashboardIdentity> {
        .unavailable
    }

    public func approvals(
        scope: SessionScope, kind: ManagementApprovalKind
    ) async -> ManagementReadResult<ManagementReadWindow<ManagementApproval>> {
        .unavailable
    }

    public func people(scope: SessionScope) async -> ManagementReadResult<ManagementReadWindow<ManagementPerson>> {
        .unavailable
    }

    public func person(
        scope: SessionScope, subject: ManagementPersonSubject
    ) async -> ManagementReadResult<ManagementPersonDetail> {
        .unavailable
    }

    public func myTasks(scope: SessionScope) async -> ManagementReadResult<ManagementReadWindow<ManagementTask>> {
        .unavailable
    }
}
