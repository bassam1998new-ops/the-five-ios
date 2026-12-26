import CoreAuth
import CoreObservability
import Foundation
import OpenAPIRuntime

/// One checked server address and everything the app builds on it.
public struct ServerConnection: Sendable {
    public let serverURL: URL
    let network: NetworkClient
    let transport: any ClientTransport
    let build: Int

    /// Nil unless the address is a plain `https` origin and the build number is usable.
    public init?(
        address: String?,
        build: Int?,
        observability: Observability,
        language: @escaping @Sendable () -> String
    ) {
        self.init(
            address: address, build: build, observability: observability,
            language: language, transport: LiveTransport.shared
        )
    }

    init?(
        address: String?, build: Int?, observability: Observability,
        language: @escaping @Sendable () -> String, transport: any ClientTransport
    ) {
        guard let address, let build, (1 ... 999_999_999).contains(build),
              let url = URL(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https", url.host?.isEmpty == false,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/"
        else { return nil }
        serverURL = url
        network = NetworkClient(
            observability: observability, identity: AppClientIdentity(build: build, language: language)
        )
        self.transport = transport
        self.build = build
    }

    public var sessionTransport: any SessionTransport {
        GeneratedSessionTransport(network: network, serverURL: serverURL, transport: transport)
    }

    public var authWorkflow: any AuthWorkflowServing {
        GeneratedAuthWorkflow(network: network, serverURL: serverURL, transport: transport)
    }

    public var launchConfiguration: any LaunchConfigurationProviding {
        LiveLaunchConfiguration(network: network, serverURL: serverURL, installedBuild: build, transport: transport)
    }

    public func api(authorization: any SessionAuthorizationProviding) -> LiveAPI {
        LiveAPI(serverURL: serverURL, network: network, authorization: authorization, transport: transport)
    }
}

#if DEBUG
public extension ServerConnection {
    /// The real client code against an in-process server with invented data. Nothing leaves the device.
    static func preview(
        _ server: PreviewServer, observability: Observability = Observability(),
        language: @escaping @Sendable () -> String = { "en" }
    ) -> ServerConnection? {
        ServerConnection(
            address: "https://preview.example.invalid", build: 1, observability: observability,
            language: language, transport: server
        )
    }
}
#endif
