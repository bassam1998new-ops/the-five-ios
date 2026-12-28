import CoreAuth
import CoreContracts
import CoreNetwork
import CoreObservability
import DesignSystem
@testable import FeatureHR
import Foundation
import Testing

private final class MemoryCredential: RefreshCredentialStore, @unchecked Sendable {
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

/// A signed-in person on the preview server, through the real session code.
struct SignedIn {
    let server: PreviewServer
    let session: AuthSession
    let scope: SessionScope
    let api: LiveAPI
    let person: PreviewPerson

    init(_ person: PreviewPerson, server: PreviewServer = PreviewServer()) async throws {
        let connection = try #require(ServerConnection.preview(server))
        session = AuthSession(
            store: MemoryCredential(person.refreshCredential), transport: connection.sessionTransport
        )
        guard case let .authorized(scope) = await session.restore() else {
            throw SessionError.signedOut
        }
        self.server = server
        self.scope = scope
        self.person = person
        api = connection.api(authorization: session)
    }

    @MainActor
    func context(
        features: Set<HRServerFeature> = [], capabilities: Set<HRCapability> = [],
        destinations: Set<HRSpaceDestination> = [], space: HRSpace = .employee,
        interviewIntentStore: InterviewIntentStore? = nil,
        report: @escaping @MainActor (APIProblem) -> Void = { _ in }
    ) async throws -> HRFeatureContext {
        let authority = try #require(await session.authority(for: scope))
        return HRFeatureContext(
            scope: scope, api: api, space: space, organizationName: authority.organizationName,
            employeeID: authority.employeeID, destinations: destinations,
            features: features, capabilities: capabilities, language: .english,
            open: { _ in }, report: report,
            account: HRAccountActions(setLanguage: { _ in }, signOut: {}),
            interviewIntentStore: interviewIntentStore
        )
    }
}

extension PreviewServer {
    init(enabling features: Set<HRServerFeature>) {
        self.init(enabling: Set(features.map(\.rawValue)))
    }
}
