import Foundation

extension ObservabilitySanitizer {
    static func stripQueryAndFragment(from value: String) -> String {
        var output = ""
        var index = value.startIndex
        while index < value.endIndex {
            if isURLLikeStart(value, at: index) {
                let end = urlLikeEnd(value, from: index)
                output += stripQueryAndFragment(fromToken: String(value[index ..< end]))
                index = end
            } else {
                output.append(value[index])
                index = value.index(after: index)
            }
        }
        return output
    }

    static func redactEmails(in value: String) -> String {
        guard value.contains("@") else {
            return value
        }
        return redactSeparatedAddresses(in: value, separator: "@")
    }

    static func redactEncodedEmails(in value: String) -> String {
        guard value.range(of: "%40", options: .caseInsensitive) != nil else {
            return value
        }
        return redactSeparatedAddresses(in: value, separator: "%40")
    }

    static func redactSensitiveQueryItems(in value: String) -> String {
        guard value.contains("="), value.contains("?") || value.contains("&") else {
            return value
        }
        var output = ""
        var index = value.startIndex
        while index < value.endIndex {
            let character = value[index]
            if character == "?" || character == "&" {
                output.append(character)
                let keyStart = value.index(after: index)
                if let item = sensitiveQueryItem(in: value, from: keyStart) {
                    output += value[keyStart ..< item.valueStart]
                    output += redacted
                    index = item.valueEnd
                    continue
                }
                index = keyStart
                continue
            }
            output.append(character)
            index = value.index(after: index)
        }
        return output
    }

    private static func isURLLikeStart(_ value: String, at index: String.Index) -> Bool {
        let remainder = value[index...]
        if remainder.hasPrefix("https://") || remainder.hasPrefix("http://") {
            return true
        }
        if value[index] == "/" {
            if index == value.startIndex {
                return true
            }
            let previous = value[value.index(before: index)]
            return isURLBoundary(previous)
        }
        return isRelativeURLStart(value, at: index)
    }

    private static func urlLikeEnd(_ value: String, from start: String.Index) -> String.Index {
        var index = start
        while index < value.endIndex, value[index].isWhitespace == false {
            index = value.index(after: index)
        }
        return index
    }

    private static func stripQueryAndFragment(fromToken token: String) -> String {
        if let queryIndex = token.firstIndex(of: "?") {
            return String(token[..<queryIndex])
        }
        if let fragmentIndex = token.firstIndex(of: "#") {
            return String(token[..<fragmentIndex])
        }
        return token
    }

    private static func redactSeparatedAddresses(in value: String, separator: String) -> String {
        var output = ""
        var searchStart = value.startIndex
        while let separatorRange = value.range(
            of: separator,
            options: .caseInsensitive,
            range: searchStart ..< value.endIndex
        ) {
            let localStart = localPartStart(in: value, before: separatorRange.lowerBound)
            let domainEnd = domainEnd(in: value, after: separatorRange.upperBound)
            if localStart < separatorRange.lowerBound, domainEnd > separatorRange.upperBound {
                output += value[searchStart ..< localStart]
                output += redacted
                searchStart = domainEnd
            } else {
                output += value[searchStart ..< separatorRange.upperBound]
                searchStart = separatorRange.upperBound
            }
        }
        output += value[searchStart...]
        return output
    }

    private static func localPartStart(
        in value: String,
        before separator: String.Index
    ) -> String.Index {
        var index = separator
        var count = 0
        while index > value.startIndex, count < 64 {
            let previous = value.index(before: index)
            let character = value[previous]
            if isEmailBoundary(character) {
                break
            }
            index = previous
            count += 1
        }
        return index
    }

    private static func domainEnd(in value: String, after separator: String.Index) -> String.Index {
        var index = separator
        var count = 0
        var sawDot = false
        var lastDot = separator
        while index < value.endIndex, count < 253 {
            let character = value[index]
            if isDomainCharacter(character) == false {
                break
            }
            if character == "." {
                let next = value.index(after: index)
                if next == value.endIndex || isDomainCharacter(value[next]) == false {
                    break
                }
                sawDot = true
                lastDot = index
            }
            index = value.index(after: index)
            count += 1
        }
        guard sawDot else {
            return separator
        }
        let tldStart = value.index(after: lastDot)
        let tldCount = value[tldStart ..< index].count
        if tldCount < 2 {
            return separator
        }
        return index
    }

    static func redactOpaquePathTokens(in value: String) -> String {
        guard value.contains("/") else {
            return value
        }
        var output = ""
        var index = value.startIndex
        while index < value.endIndex {
            output.append(value[index])
            if value[index] == "/" {
                let segmentStart = value.index(after: index)
                let segmentEnd = pathSegmentEnd(in: value, from: segmentStart)
                let segment = String(value[segmentStart ..< segmentEnd])
                if isOpaquePathSegment(segment) {
                    output += redacted
                    index = segmentEnd
                    continue
                }
            }
            index = value.index(after: index)
        }
        return output
    }

    private static func isRelativeURLStart(_ value: String, at index: String.Index) -> Bool {
        guard isRelativeURLBoundary(before: index, in: value) else {
            return false
        }
        var cursor = index
        var sawSlash = false
        var sawPathCharacter = false
        var lowercaseOnly = true
        while cursor < value.endIndex, isRelativePathCharacter(value[cursor]) {
            sawPathCharacter = true
            if value[cursor] == "/" {
                sawSlash = true
            }
            if value[cursor].isUppercase {
                lowercaseOnly = false
            }
            cursor = value.index(after: cursor)
        }
        guard sawPathCharacter, cursor < value.endIndex else {
            return false
        }
        if value[cursor] == "#" {
            return sawSlash || lowercaseOnly
        }
        guard value[cursor] == "?" else {
            return false
        }
        let queryStart = value.index(after: cursor)
        guard hasQueryAssignment(in: value, from: queryStart) else {
            return false
        }
        return sawSlash || lowercaseOnly
    }

    private static func isRelativeURLBoundary(before index: String.Index, in value: String) -> Bool {
        guard index > value.startIndex else {
            return true
        }
        return isURLBoundary(value[value.index(before: index)])
    }

    private static func isURLBoundary(_ character: Character) -> Bool {
        character.isWhitespace || character == "\"" || character == "'" || character == "("
            || character == "<"
    }

    private static func isRelativePathCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "/" || character == "-"
            || character == "_" || character == "." || character == "~"
    }

    private static func hasQueryAssignment(in value: String, from start: String.Index) -> Bool {
        var index = start
        var sawKey = false
        while index < value.endIndex, isQueryKeyCharacter(value[index]) {
            sawKey = true
            index = value.index(after: index)
        }
        return sawKey && index < value.endIndex && value[index] == "="
    }

    private static func isQueryKeyCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "_" || character == "-"
    }

    private struct QueryItemMatch {
        var valueStart: String.Index
        var valueEnd: String.Index
    }

    private static func sensitiveQueryItem(
        in value: String,
        from keyStart: String.Index
    ) -> QueryItemMatch? {
        var index = keyStart
        while index < value.endIndex, isQueryKeyCharacter(value[index]) {
            index = value.index(after: index)
        }
        guard index > keyStart, index < value.endIndex, value[index] == "=" else {
            return nil
        }
        let key = String(value[keyStart ..< index]).lowercased()
        guard sensitiveQueryKeys.contains(key) else {
            return nil
        }
        let valueStart = value.index(after: index)
        var valueEnd = valueStart
        while valueEnd < value.endIndex, isQueryValueCharacter(value[valueEnd]) {
            valueEnd = value.index(after: valueEnd)
        }
        return QueryItemMatch(valueStart: valueStart, valueEnd: valueEnd)
    }

    private static let sensitiveQueryKeys: Set<String> = [
        "access_token",
        "api-key",
        "api_key",
        "apikey",
        "auth",
        "authorization",
        "client_secret",
        "code",
        "cookie",
        "id_token",
        "otp",
        "password",
        "pin",
        "refresh_token",
        "secret",
        "session",
        "session-token",
        "session_id",
        "session_token",
        "token",
    ]

    private static func isQueryValueCharacter(_ character: Character) -> Bool {
        character.isWhitespace == false && character != "&" && character != "#" && character != "\""
            && character != "'"
    }

    private static func pathSegmentEnd(in value: String, from start: String.Index) -> String.Index {
        var index = start
        while index < value.endIndex, isPathSegmentCharacter(value[index]) {
            index = value.index(after: index)
        }
        return index
    }

    private static func isPathSegmentCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "-" || character == "_"
    }

    private static func isOpaquePathSegment(_ segment: String) -> Bool {
        guard segment.count >= 20 else {
            return false
        }
        if isUUIDPathSegment(segment) {
            return false
        }
        if isReadablePathSegment(segment) {
            return false
        }
        let hasDigit = segment.contains(where: \.isNumber)
        let hasLetter = segment.contains(where: \.isLetter)
        if isHexPathSegment(segment) {
            return true
        }
        if hasDigit, hasLetter {
            return true
        }
        let hasUppercase = segment.contains(where: \.isUppercase)
        let hasLowercase = segment.contains(where: \.isLowercase)
        return hasUppercase && hasLowercase
    }

    private static func isReadablePathSegment(_ segment: String) -> Bool {
        segment.contains("-")
            && segment.allSatisfy { character in
                character.isLowercase || character == "-"
            }
    }

    private static func isHexPathSegment(_ segment: String) -> Bool {
        segment.allSatisfy(\.isHexDigit)
    }

    private static func isUUIDPathSegment(_ segment: String) -> Bool {
        let parts = segment.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 5 else {
            return false
        }
        let lengths = [8, 4, 4, 4, 12]
        return zip(parts, lengths).allSatisfy { part, length in
            part.count == length && part.allSatisfy(\.isHexDigit)
        }
    }

    private static func isEmailBoundary(_ character: Character) -> Bool {
        character.isWhitespace || character == "@" || character == "\"" || character == "'"
            || character == "<" || character == ">" || character == "(" || character == ")"
            || character == "[" || character == "]" || character == "{" || character == "}"
            || character == "," || character == ";" || character == ":"
    }

    private static func isDomainCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "." || character == "-"
    }
}
