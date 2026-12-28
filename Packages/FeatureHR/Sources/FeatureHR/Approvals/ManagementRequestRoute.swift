import CoreNetwork
import Foundation

/// The exact record selected from Management Home or an authenticated server bell link.
public enum ManagementRequestRoute: Hashable, Sendable {
    case inbox(ApprovalItem.ID)
    case teamLeave(UUID)

    /// The canonical HR leave bell path includes the request ID. No title, arbitrary URL, bank
    /// request or service request can be substituted for this exact route.
    public static func leaveNotice(_ path: String?) -> ManagementRequestRoute? {
        guard let path, let parts = URLComponents(string: path),
              parts.scheme == nil, parts.host == nil, parts.path == "/leaves",
              parts.fragment == nil, let items = parts.queryItems, items.count == 1,
              items[0].name == "request", let value = items[0].value,
              let id = UUID(uuidString: value), id.uuidString.lowercased() == value.lowercased()
        else { return nil }
        return .teamLeave(id)
    }
}
