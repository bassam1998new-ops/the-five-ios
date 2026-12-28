import Foundation
import OpenAPIRuntime

public struct BilingualText: Equatable, Sendable {
    public let english: String
    public let arabic: String

    public init(english: String, arabic: String) {
        self.english = english
        self.arabic = arabic
    }

    public func text(arabic useArabic: Bool) -> String {
        useArabic ? arabic : english
    }
}

public enum MobileLaunchGate: Equatable, Sendable {
    case unavailable
    case maintenance(title: BilingualText, body: BilingualText)
    case updateRequired(url: URL, latestName: String)
    case updateRecommended(url: URL, latestName: String)
    case supported

    /// False while the app must not open a workspace at all.
    public var admits: Bool {
        switch self {
        case .supported, .updateRecommended: true
        case .unavailable, .maintenance, .updateRequired: false
        }
    }
}

/// What the server says about this build and which features it can answer today.
public struct MobileLaunchConfiguration: Equatable, Sendable {
    public let gate: MobileLaunchGate
    /// Only an explicit `true` opens a feature. A missing or odd value keeps it out of the app.
    public let enabledFeatures: Set<String>

    public init(gate: MobileLaunchGate, enabledFeatures: Set<String>) {
        self.gate = gate
        self.enabledFeatures = gate.admits ? enabledFeatures : []
    }

    public static let unavailable = Self(gate: .unavailable, enabledFeatures: [])
}

public protocol LaunchConfigurationProviding: Sendable {
    func load() async -> MobileLaunchConfiguration
}

public struct LiveLaunchConfiguration: LaunchConfigurationProviding {
    private let network: NetworkClient
    private let serverURL: URL
    private let installedBuild: Int
    private let transport: any ClientTransport

    public init(network: NetworkClient, serverURL: URL, installedBuild: Int) {
        self.init(
            network: network, serverURL: serverURL, installedBuild: installedBuild, transport: LiveTransport.shared
        )
    }

    init(network: NetworkClient, serverURL: URL, installedBuild: Int, transport: any ClientTransport) {
        self.network = network
        self.serverURL = serverURL
        self.installedBuild = installedBuild
        self.transport = transport
    }

    public func load() async -> MobileLaunchConfiguration {
        do {
            let client = network.generatedClient(serverURL: serverURL, transport: transport)
            let output = try await client.getMobileConfig(.init(query: .init(platform: "ios")))
            return try MobileConfigProjection.configuration(
                response: output.ok.body.json, installedBuild: installedBuild
            )
        } catch {
            return .unavailable
        }
    }
}

enum MobileConfigProjection {
    static func configuration(
        response: Components.Schemas.MobileConfigResponse, installedBuild: Int
    ) -> MobileLaunchConfiguration {
        let flags = response.data.featureFlags.additionalProperties
        return MobileLaunchConfiguration(
            gate: gate(response: response, installedBuild: installedBuild),
            enabledFeatures: Set(flags.filter { $0.value.value as? Bool == true }.keys)
        )
    }

    static func gate(response: Components.Schemas.MobileConfigResponse, installedBuild: Int) -> MobileLaunchGate {
        let config = response.data
        guard response.ok, config.platform == .ios, installedBuild >= 0,
              config.minSupportedCode >= 0,
              config.minSupportedCode <= config.recommendedCode,
              config.recommendedCode <= config.latestCode,
              !config.latestName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let url = secureURL(config.updateUrl)
        else {
            return .unavailable
        }
        if config.maintenanceEnabled {
            guard let title = bilingual(config.maintenanceTitleEn, config.maintenanceTitleAr),
                  let body = bilingual(config.maintenanceBodyEn, config.maintenanceBodyAr)
            else {
                return .unavailable
            }
            return .maintenance(title: title, body: body)
        }
        if installedBuild < config.minSupportedCode {
            return .updateRequired(url: url, latestName: config.latestName)
        }
        if installedBuild < config.recommendedCode {
            return .updateRecommended(url: url, latestName: config.latestName)
        }
        return .supported
    }

    private static func bilingual(_ english: String?, _ arabic: String?) -> BilingualText? {
        guard let english = nonempty(english), let arabic = nonempty(arabic) else { return nil }
        return BilingualText(english: english, arabic: arabic)
    }

    private static func nonempty(_ value: String?) -> String? {
        guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return value
    }

    private static func secureURL(_ value: String) -> URL? {
        guard let components = URLComponents(string: value),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil
        else {
            return nil
        }
        return components.url
    }
}
