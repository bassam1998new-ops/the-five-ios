import CoreAuth
import CoreContracts
import CoreNetwork
import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

private final class PeopleMemoryStore: RefreshCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?

    init(_ value: String?) {
        self.value = value
    }

    func read() throws -> String? {
        lock.withLock { value }
    }

    func write(_ refreshToken: String) throws {
        lock.withLock { value = refreshToken }
    }

    func clear() throws {
        lock.withLock { value = nil }
    }
}

/// A signed-in person's management page context on the preview server.
@MainActor
final class StaffPage {
    static let features: Set<String> = ["people", "access_requests", "search", "documents", "projects", "tasks"]

    let server: PreviewServer
    private(set) var opened: [HRSpaceDestination] = []
    private(set) var reported: [APIProblem] = []
    private var made: HRFeatureContext?
    private let session: AuthSession

    var context: HRFeatureContext {
        get throws { try #require(made) }
    }

    init(_ person: PreviewPerson = .owner, server: PreviewServer? = nil) async throws {
        let server = server ?? PreviewServer(enabling: Self.features)
        self.server = server
        let connection = try #require(ServerConnection.preview(server))
        let session = AuthSession(
            store: PeopleMemoryStore(person.refreshCredential), transport: connection.sessionTransport
        )
        self.session = session
        guard case let .authorized(scope) = await session.restore() else {
            throw SessionError.signedOut
        }
        let authority = try #require(await session.authority(for: scope))
        let grants = HRWorkspaceAccess.grants(authority: authority, enabledFeatures: Self.features)
        let grant = grants.first { $0.space == .management } ?? grants.first
        made = HRFeatureContext(
            scope: scope, api: connection.api(authorization: session), space: grant?.space ?? .employee,
            organizationName: authority.organizationName, employeeID: authority.employeeID,
            destinations: grant?.destinations ?? [], features: Self.features, language: .english,
            open: { [weak self] in self?.opened.append($0) }, report: { [weak self] in self?.reported.append($0) },
            account: HRAccountActions(setLanguage: { _ in }, signOut: {})
        )
    }
}
