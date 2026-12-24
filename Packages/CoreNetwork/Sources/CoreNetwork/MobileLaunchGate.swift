import Foundation

public enum MobileLaunchGate: Equatable, Sendable {
    case unavailable
    case maintenance(title: String, body: String)
    case updateRequired(url: URL, latestName: String)
    case updateRecommended(url: URL, latestName: String)
    case supported

    /// The pinned operation lacks a typed platform query. Do not request its non-iOS default.
    public static var currentContract: MobileLaunchGate {
        .unavailable
    }
}

enum MobileConfigProjection {
    static func gate(
        response: Components.Schemas.MobileConfigResponse,
        installedBuild: Int,
        arabic: Bool
    ) -> MobileLaunchGate {
        let config = response.data
        guard response.ok, config.platform == .ios, installedBuild >= 0,
              config.minSupportedCode >= 0,
              config.minSupportedCode <= config.recommendedCode,
              config.recommendedCode <= config.latestCode,
              !config.latestName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let url = secureURL(String(describing: config.updateUrl))
        else {
            return .unavailable
        }
        if config.maintenanceEnabled {
            guard let titleEn = nonempty(config.maintenanceTitleEn),
                  let titleAr = nonempty(config.maintenanceTitleAr),
                  let bodyEn = nonempty(config.maintenanceBodyEn),
                  let bodyAr = nonempty(config.maintenanceBodyAr)
            else {
                return .unavailable
            }
            return .maintenance(title: arabic ? titleAr : titleEn, body: arabic ? bodyAr : bodyEn)
        }
        if installedBuild < config.minSupportedCode {
            return .updateRequired(url: url, latestName: config.latestName)
        }
        if installedBuild < config.recommendedCode {
            return .updateRecommended(url: url, latestName: config.latestName)
        }
        return .supported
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
