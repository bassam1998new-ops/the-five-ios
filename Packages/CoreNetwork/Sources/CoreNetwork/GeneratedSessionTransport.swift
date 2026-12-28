import CoreAuth
import Foundation
import OpenAPIRuntime

/// Session lifecycle operations backed only by the pinned generated OpenAPI client.
public struct GeneratedSessionTransport: SessionTransport {
    private let network: NetworkClient
    private let serverURL: URL
    private let transport: any ClientTransport

    public init(network: NetworkClient, serverURL: URL) {
        self.init(network: network, serverURL: serverURL, transport: LiveTransport.shared)
    }

    init(network: NetworkClient, serverURL: URL, transport: any ClientTransport) {
        self.network = network
        self.serverURL = serverURL
        self.transport = transport
    }

    public func refresh(refreshToken: String) async throws -> SessionTokens {
        let client = network.generatedClient(serverURL: serverURL, transport: transport)
        do {
            let result = try await client.authRefresh(.init(body: .json(.init(refreshToken: refreshToken))))
            switch result {
            case let .ok(response):
                let payload = try response.body.json
                guard payload.ok else { throw SessionTransportFailure.invalidResponse }
                return SessionTokens(
                    accessToken: payload.data.accessToken,
                    refreshToken: payload.data.refreshToken,
                    expiresIn: payload.data.expiresIn
                )
            case let .unauthorized(response):
                let payload = try response.body.json
                // The refresh endpoint explicitly documents a rejected/expired refresh credential.
                guard !payload.ok, payload.error.code == "unauthenticated" else {
                    throw SessionTransportFailure.invalidResponse
                }
                throw SessionTransportFailure.invalidRefresh
            case .upgradeRequired: throw SessionTransportFailure.refused(.updateRequired)
            case .tooManyRequests: throw SessionTransportFailure.rateLimited
            case .serviceUnavailable: throw SessionTransportFailure.unavailable
            default: throw SessionTransportFailure.invalidResponse
            }
        } catch {
            throw sanitizedFailure(error)
        }
    }

    public func session(accessToken: String) async throws -> SessionContext {
        let client = network.generatedClient(serverURL: serverURL, accessToken: accessToken, transport: transport)
        do {
            switch try await client.getSession() {
            case let .ok(response):
                let payload = try response.body.json
                guard payload.ok else { throw SessionTransportFailure.invalidResponse }
                let data = payload.data
                return SessionContext(
                    userID: data.user_id,
                    sessionID: data.session_id,
                    organizationID: data.org_id,
                    personID: data.person_id,
                    isActive: data.lifecycle == .active,
                    authority: SessionAuthorityProjection.authority(data)
                )
            case .unauthorized: throw SessionTransportFailure.unauthenticated
            case let .forbidden(response):
                let payload = try response.body.json
                switch payload.error.code {
                case "mfa_required": throw SessionTransportFailure.needsMFA
                case "terms_required": throw SessionTransportFailure.needsTerms
                case "pending_signup": throw SessionTransportFailure.refused(.signupIncomplete)
                case "workspace_suspended": throw SessionTransportFailure.refused(.workspaceSuspended)
                case "workspace_denied", "foreign_workspace":
                    throw SessionTransportFailure.refused(.workspaceDenied)
                default: throw SessionTransportFailure.forbidden
                }
            case .upgradeRequired: throw SessionTransportFailure.refused(.updateRequired)
            case .tooManyRequests: throw SessionTransportFailure.rateLimited
            case .serviceUnavailable: throw SessionTransportFailure.unavailable
            default: throw SessionTransportFailure.invalidResponse
            }
        } catch {
            throw sanitizedFailure(error)
        }
    }

    public func signOut(accessToken: String) async throws {
        let client = network.generatedClient(serverURL: serverURL, accessToken: accessToken, transport: transport)
        do {
            switch try await client.authSignOut() {
            case let .ok(response):
                let payload = try response.body.json
                guard payload.ok, payload.data.signedOut else { throw SessionTransportFailure.invalidResponse }
            case .unauthorized: throw SessionTransportFailure.unauthenticated
            case .tooManyRequests: throw SessionTransportFailure.rateLimited
            case .serviceUnavailable: throw SessionTransportFailure.unavailable
            default: throw SessionTransportFailure.invalidResponse
            }
        } catch {
            throw sanitizedFailure(error)
        }
    }

    /// ClientError can carry credential-containing input and request bodies. Never stringify or log it.
    private func sanitizedFailure(_ error: any Error) -> SessionTransportFailure {
        if let failure = error as? SessionTransportFailure {
            return failure
        }
        if let clientError = error as? ClientError, clientError.underlyingError is DecodingError {
            return .invalidResponse
        }
        if error is DecodingError {
            return .invalidResponse
        }
        return .unavailable
    }
}
