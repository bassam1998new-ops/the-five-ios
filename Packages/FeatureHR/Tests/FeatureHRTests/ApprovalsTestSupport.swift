import CoreAuth
import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

private final class ApprovalsMemoryStore: RefreshCredentialStore, @unchecked Sendable {
    private let lock = NSLock()
    private var value: String?

    init(_ value: String) {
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

/// A signed-in person with an approvals page open, on the preview server.
@MainActor
final class ApprovalsSetup {
    let server: PreviewServer
    let model: ApprovalsModel
    private(set) var reported: [APIProblem.Kind] = []

    private init(server: PreviewServer, model: ApprovalsModel) {
        self.server = server
        self.model = model
    }

    static func open(
        _ person: PreviewPerson, _ source: ApprovalsModel.Source = .inbox, server: PreviewServer = PreviewServer()
    ) async throws -> ApprovalsSetup {
        let connection = try #require(ServerConnection.preview(server))
        let session = AuthSession(
            store: ApprovalsMemoryStore(person.refreshCredential), transport: connection.sessionTransport
        )
        guard case let .authorized(scope) = await session.restore() else {
            throw SessionError.signedOut
        }
        let box = Box()
        let model = ApprovalsModel(
            source: source, api: connection.api(authorization: session), scope: scope,
            report: { box.setup?.reported.append($0.kind) }
        )
        let setup = ApprovalsSetup(server: server, model: model)
        box.setup = setup
        await model.reload()
        return setup
    }

    @MainActor
    private final class Box {
        weak var setup: ApprovalsSetup?
    }

    func id(_ number: String) throws -> ApprovalItem.ID {
        try #require(model.load.value?.first { $0.number == number }).id
    }
}
