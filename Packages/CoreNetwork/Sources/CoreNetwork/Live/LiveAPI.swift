import CoreAuth
import Foundation
import HTTPTypes
import OpenAPIRuntime
import OpenAPIURLSession

/// The one way feature code reaches the server: a session scope in, a typed value or problem out.
/// Feature adapters live in this module because generated types are internal to it.
public struct LiveAPI: Sendable {
    let serverURL: URL
    let network: NetworkClient
    let authorization: any SessionAuthorizationProviding
    let transport: any ClientTransport

    public init(serverURL: URL, network: NetworkClient, authorization: any SessionAuthorizationProviding) {
        self.init(
            serverURL: serverURL, network: network, authorization: authorization, transport: LiveTransport.shared
        )
    }

    init(
        serverURL: URL, network: NetworkClient, authorization: any SessionAuthorizationProviding,
        transport: any ClientTransport
    ) {
        self.serverURL = serverURL
        self.network = network
        self.authorization = authorization
        self.transport = transport
    }

    /// Any answer other than 200 arrives here as an `APIProblem`, so callers read `.ok.body.json`.
    /// The answer is dropped when the account changed while it was on its way.
    func read<Value: Sendable>(
        _ scope: SessionScope,
        _ operation: (Client) async throws -> Value
    ) async -> Result<Value, APIProblem> {
        do {
            let value = try await operation(client(scope))
            guard await authorization.owns(scope), !Task.isCancelled else { return .failure(.init(.signedOut)) }
            return .success(value)
        } catch {
            return .failure(APIProblem(error))
        }
    }

    /// `key` identifies one user action. Send the same key and the same content on every retry.
    /// A confirmed answer is always returned: the change was saved whatever happened to the screen.
    /// A repeated key may answer with `.savedEarlier`, which is a confirmation too.
    func write<Value: Sendable>(
        _ scope: SessionScope,
        key: UUID,
        _ operation: (Client, String) async throws -> Value
    ) async -> Result<Value, APIProblem> {
        let header = key.uuidString.lowercased()
        do {
            return try await .success(operation(client(scope), header))
        } catch {
            let first = APIProblem(error)
            // A refused token means the server did nothing. The session is renewed by now, and the
            // key stops a second save, so one more send is safe.
            guard first.kind == .signedOut, await authorization.prepareRead(for: scope) else {
                return .failure(first)
            }
        }
        do {
            return try await .success(operation(client(scope), header))
        } catch {
            return .failure(APIProblem(error))
        }
    }

    private func client(_ scope: SessionScope) -> Client {
        network.generatedScopedClient(
            serverURL: serverURL, scope: scope, authorization: authorization,
            transport: transport, middlewares: [ProblemMiddleware(), ExplicitNullMiddleware(), ProofTypeMiddleware()]
        )
    }
}

/// Turns a refusal into a typed error once, instead of in every operation.
struct ProblemMiddleware: ClientMiddleware {
    private static let limit = 64 * 1024

    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await next(request, body, baseURL)
        guard response.status.code >= 300 else { return (response, content) }
        var envelope: Components.Schemas.ErrorEnvelope?
        if let content, let data = try? await Data(collecting: content, upTo: Self.limit) {
            envelope = try? JSONDecoder().decode(Components.Schemas.ErrorEnvelope.self, from: data)
        }
        throw APIProblem(
            status: response.status.code, envelope: envelope, isStoredAnswer: APIProblem.isStored(response)
        )
    }
}

/// A proof file arrives as the photo or video type it is, while the contract names only raw bytes.
struct ProofTypeMiddleware: ClientMiddleware {
    func intercept(
        _ request: HTTPRequest,
        body: HTTPBody?,
        baseURL: URL,
        operationID: String,
        next: @Sendable (HTTPRequest, HTTPBody?, URL) async throws -> (HTTPResponse, HTTPBody?)
    ) async throws -> (HTTPResponse, HTTPBody?) {
        var (response, content) = try await next(request, body, baseURL)
        if operationID == "getAttendanceCorrectionsIdEvidenceEvidenceId", response.status.code == 200 {
            response.headerFields[.contentType] = "application/octet-stream"
        }
        return (response, content)
    }
}

/// Personal data stays in memory: no response cache, no cookies, no stored credentials.
public enum LiveTransport {
    static let shared: any ClientTransport = URLSessionTransport(
        configuration: .init(session: URLSession(configuration: configuration))
    )

    static var configuration: URLSessionConfiguration {
        let value = URLSessionConfiguration.ephemeral
        value.urlCache = nil
        value.requestCachePolicy = .reloadIgnoringLocalCacheData
        value.httpCookieStorage = nil
        value.httpShouldSetCookies = false
        value.urlCredentialStorage = nil
        value.timeoutIntervalForRequest = 30
        value.timeoutIntervalForResource = 60
        return value
    }
}
