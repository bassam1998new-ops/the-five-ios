import CoreObservability
import Foundation

public struct NetworkClient: Sendable {
    public let observability: Observability
    public let requestIdMiddleware: RequestIdMiddleware
    let identity: AppClientIdentity?

    public init(observability: Observability, identity: AppClientIdentity? = nil) {
        self.observability = observability
        self.identity = identity
        requestIdMiddleware = RequestIdMiddleware(observability: observability)
    }
}

/// What this app tells the server about itself. No device or person identifier.
public struct AppClientIdentity: Sendable {
    let build: Int
    let language: @Sendable () -> String

    /// `build` is the whole-number build the server compares with its supported versions.
    /// `language` is read for every request, so a language change needs no new client.
    public init(build: Int, language: @escaping @Sendable () -> String) {
        self.build = build
        self.language = language
    }

    var headers: [(String, String)] {
        [
            ("X-App-Platform", "ios"),
            ("X-App-Version", String(max(0, build))),
            ("Accept-Language", language() == "ar" ? "ar" : "en"),
        ]
    }
}
