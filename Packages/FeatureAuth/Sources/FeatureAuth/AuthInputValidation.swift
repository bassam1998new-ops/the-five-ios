import Foundation

public enum AuthFieldIssue: String, Equatable, Sendable {
    case emailInvalid = "auth.emailInvalid"
    case passwordRequired = "auth.passwordRequired"
    case passwordTooLong = "auth.passwordTooLong"
}

/// Validates input against the pinned mobile auth contract without imposing a sign-up password policy.
public enum AuthInputValidation {
    public static func email(_ input: String) -> String? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let localPart = #"^(?!\.)(?!.*\.\.)([A-Za-z0-9_'+\-\.]*)[A-Za-z0-9_+-]"#
        let domain = #"@([A-Za-z0-9][A-Za-z0-9\-]*\.)+[A-Za-z]{2,}$"#
        let expression = localPart + domain
        guard value.unicodeScalars.count <= 320,
              value.range(of: expression, options: .regularExpression) == value.startIndex ..< value.endIndex
        else {
            return nil
        }
        return value
    }

    public static func passwordIssue(_ input: String) -> AuthFieldIssue? {
        if input.isEmpty {
            .passwordRequired
        } else if input.unicodeScalars.count > 1024 {
            .passwordTooLong
        } else {
            nil
        }
    }

    public static func codeIsValid(_ code: String) -> Bool {
        code.utf8.count == 6 && code.utf8.allSatisfy { (48 ... 57).contains($0) }
    }
}
