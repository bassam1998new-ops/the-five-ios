import Foundation

enum SafeHTTPFailureMetadata {
    private static let methods: Set<String> = ["GET", "HEAD", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"]

    static func requestID(_ value: String?) -> String? {
        guard let value, !value.isEmpty, value.utf8.count <= 128 else {
            return nil
        }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789._-:")
        return value.unicodeScalars.allSatisfy(allowed.contains) ? value : nil
    }

    static func fields(
        method: String?,
        statusCode: Int?,
        requestID: String?,
        routeTemplate: StaticString? = nil
    ) -> [String: String] {
        var result: [String: String] = [:]
        if let method, methods.contains(method) {
            result["method"] = method
        }
        if let statusCode, (100 ... 599).contains(statusCode) {
            result["statusCode"] = String(statusCode)
        }
        if let requestID = self.requestID(requestID) {
            result["requestId"] = requestID
        }
        if let routeTemplate, let route = safeTemplate(String(describing: routeTemplate)) {
            result["routeTemplate"] = route
        }
        return result
    }

    private static func safeTemplate(_ value: String) -> String? {
        let allowed = CharacterSet(
            charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789/._-{}"
        )
        guard value.hasPrefix("/"), value.utf8.count <= 160,
              value.unicodeScalars.allSatisfy(allowed.contains)
        else {
            return nil
        }
        return value
    }
}
