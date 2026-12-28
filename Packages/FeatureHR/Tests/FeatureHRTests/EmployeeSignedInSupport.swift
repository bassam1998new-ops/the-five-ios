import CoreAuth
import CoreContracts
import CoreNetwork
import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

private final class EmployeeMemoryStore: RefreshCredentialStore, @unchecked Sendable {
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

/// A signed-in person's page context on the preview server, through the real session code.
@MainActor
final class EmployeePage {
    let server: PreviewServer
    private(set) var opened: [HRSpaceDestination] = []
    private var made: HRFeatureContext?
    private let session: AuthSession

    var context: HRFeatureContext {
        get throws { try #require(made) }
    }

    init(
        _ person: PreviewPerson = .employee, server: PreviewServer = PreviewServer(),
        including extraFeatures: Set<HRServerFeature> = []
    ) async throws {
        self.server = server
        let connection = try #require(ServerConnection.preview(server))
        let session = AuthSession(
            store: EmployeeMemoryStore(person.refreshCredential), transport: connection.sessionTransport
        )
        self.session = session
        guard case let .authorized(scope) = await session.restore() else {
            throw SessionError.signedOut
        }
        let authority = try #require(await session.authority(for: scope))
        let features = Set<HRServerFeature>([.leave, .payslips, .payrollCalculate]).union(extraFeatures)
        let grant = HRWorkspaceAccess.grants(authority: authority, features: features)
            .first { $0.space == .employee }
        made = HRFeatureContext(
            scope: scope, api: connection.api(authorization: session), space: .employee,
            organizationName: authority.organizationName, employeeID: authority.employeeID,
            destinations: grant?.destinations ?? [], features: features,
            language: .english,
            open: { [weak self] in self?.opened.append($0) }, report: { _ in },
            account: HRAccountActions(setLanguage: { _ in }, signOut: {})
        )
    }
}
