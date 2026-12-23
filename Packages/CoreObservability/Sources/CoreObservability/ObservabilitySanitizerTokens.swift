import Foundation

extension ObservabilitySanitizer {
    static func redactJWTs(in value: String) -> String {
        guard value.contains("eyJ") else {
            return value
        }
        var output = ""
        var index = value.startIndex
        while index < value.endIndex {
            if isJWTStart(value, at: index) {
                if let end = jwtEnd(in: value, from: index) {
                    output += redacted
                    index = end
                    continue
                }
                let runEnd = base64URLRunEnd(in: value, from: index)
                output += value[index ..< runEnd]
                index = runEnd
                continue
            }
            output.append(value[index])
            index = value.index(after: index)
        }
        return output
    }

    static func redactGPSPairs(in value: String) -> String {
        guard value.contains(where: isDigit) else {
            return value
        }
        var output = ""
        var index = value.startIndex
        while index < value.endIndex {
            if let match = gpsPairMatch(in: value, at: index) {
                output += redacted
                index = match.end
                continue
            }
            output.append(value[index])
            index = value.index(after: index)
        }
        return output
    }

    static func redactSeparatedPhones(in value: String) -> String {
        guard value.contains(where: isDigit) else {
            return value
        }
        var output = ""
        var index = value.startIndex
        while index < value.endIndex {
            let atBoundary = isDigit(value[index]) && isTokenBoundary(before: index, in: value)
            if atBoundary, let match = separatedPhoneMatch(in: value, from: index) {
                if match.shouldRedact {
                    output += redacted
                } else {
                    output += value[match.start ..< match.end]
                }
                index = match.end
                continue
            }
            output.append(value[index])
            index = value.index(after: index)
        }
        return output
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

    private static func isJWTStart(_ value: String, at index: String.Index) -> Bool {
        value[index...].hasPrefix("eyJ")
    }

    private static func jwtEnd(in value: String, from start: String.Index) -> String.Index? {
        var index = start
        let parsed = consumeJWTPart(in: value, index: &index, minimumLength: 3)
            && consumeJWTDot(in: value, index: &index)
            && consumeJWTPart(in: value, index: &index, minimumLength: 1)
            && consumeJWTDot(in: value, index: &index)
            && consumeJWTPart(in: value, index: &index, minimumLength: 1)
        return parsed ? index : nil
    }

    private static func consumeJWTPart(
        in value: String,
        index: inout String.Index,
        minimumLength: Int
    ) -> Bool {
        var length = 0
        while index < value.endIndex, isBase64URL(value[index]) {
            index = value.index(after: index)
            length += 1
        }
        return length >= minimumLength
    }

    private static func consumeJWTDot(in value: String, index: inout String.Index) -> Bool {
        skipWhitespace(in: value, index: &index)
        guard index < value.endIndex, value[index] == "." else {
            return false
        }
        index = value.index(after: index)
        skipWhitespace(in: value, index: &index)
        return true
    }

    private static func skipWhitespace(in value: String, index: inout String.Index) {
        while index < value.endIndex, value[index].isWhitespace {
            index = value.index(after: index)
        }
    }

    private static func base64URLRunEnd(in value: String, from start: String.Index) -> String.Index {
        var index = start
        while index < value.endIndex, isBase64URL(value[index]) {
            index = value.index(after: index)
        }
        if index == start {
            return value.index(after: start)
        }
        return index
    }

    private static func isBase64URL(_ character: Character) -> Bool {
        character.isASCII
            && (character.isLetter || character.isNumber || character == "-" || character == "_")
    }

    private struct TextMatch {
        var start: String.Index
        var end: String.Index
        var shouldRedact: Bool
    }

    private static func gpsPairMatch(in value: String, at index: String.Index) -> TextMatch? {
        guard isTokenBoundary(before: index, in: value),
              let first = parseDecimal(in: value, from: index),
              first.fractionDigits >= 2
        else {
            return nil
        }
        var cursor = first.end
        skipInlineSpaces(in: value, index: &cursor)
        guard cursor < value.endIndex else {
            return nil
        }
        if value[cursor] == "," {
            cursor = value.index(after: cursor)
            skipInlineSpaces(in: value, index: &cursor)
        } else if first.end < value.endIndex, value[first.end] == " " || value[first.end] == "\t" {
            skipInlineSpaces(in: value, index: &cursor)
        } else {
            return nil
        }
        guard let second = parseDecimal(in: value, from: cursor),
              second.fractionDigits >= 2,
              isTokenBoundary(after: second.end, in: value),
              isLatitude(first.value),
              isLongitude(second.value)
        else {
            return nil
        }
        return TextMatch(start: index, end: second.end, shouldRedact: true)
    }

    private struct DecimalParse {
        var value: Double
        var fractionDigits: Int
        var end: String.Index
    }

    private static func parseDecimal(in value: String, from start: String.Index) -> DecimalParse? {
        var index = start
        if index < value.endIndex, value[index] == "-" || value[index] == "+" {
            index = value.index(after: index)
        }
        let integerStart = index
        while index < value.endIndex, isDigit(value[index]) {
            index = value.index(after: index)
        }
        guard index > integerStart, index < value.endIndex, value[index] == "." else {
            return nil
        }
        index = value.index(after: index)
        let fractionStart = index
        while index < value.endIndex, isDigit(value[index]) {
            index = value.index(after: index)
        }
        let fractionDigits = value[fractionStart ..< index].count
        guard fractionDigits > 0, let parsed = Double(value[start ..< index]) else {
            return nil
        }
        return DecimalParse(value: parsed, fractionDigits: fractionDigits, end: index)
    }

    private static func isLatitude(_ value: Double) -> Bool { value >= -90 && value <= 90 }

    private static func isLongitude(_ value: Double) -> Bool { value >= -180 && value <= 180 }

    private static func skipInlineSpaces(in value: String, index: inout String.Index) {
        while index < value.endIndex, value[index] == " " || value[index] == "\t" {
            index = value.index(after: index)
        }
    }

    private static func separatedPhoneMatch(in value: String, from start: String.Index) -> TextMatch? {
        var groups: [String] = []
        var separators: [Character] = []
        var index = start
        while true {
            let groupStart = index
            while index < value.endIndex, isDigit(value[index]) {
                index = value.index(after: index)
            }
            let group = String(value[groupStart ..< index])
            if group.isEmpty {
                return nil
            }
            groups.append(group)
            guard index < value.endIndex, isPhoneSeparator(value[index]) else {
                break
            }
            let separator = value[index]
            let next = value.index(after: index)
            guard next < value.endIndex, isDigit(value[next]) else {
                break
            }
            separators.append(separator)
            index = next
        }
        guard groups.count >= 3, isTokenBoundary(after: index, in: value) else {
            return nil
        }
        let shouldRedact = isPhoneNumber(groups: groups, separators: separators)
        return TextMatch(start: start, end: index, shouldRedact: shouldRedact)
    }

    private static func isPhoneNumber(groups: [String], separators: [Character]) -> Bool {
        if isISODatePrefix(groups: groups, separators: separators) {
            return false
        }
        if isIPv4(groups: groups, separators: separators) {
            return false
        }
        if isDottedVersion(groups: groups, separators: separators) {
            return false
        }
        let digitCount = groups.reduce(0) { $0 + $1.count }
        guard digitCount >= 7 else {
            return false
        }
        return groups.allSatisfy { $0.count >= 2 && $0.count <= 4 }
    }

    private static func isISODatePrefix(groups: [String], separators: [Character]) -> Bool {
        guard groups.count >= 3, separators.count >= 2 else {
            return false
        }
        return groups[0].count == 4
            && groups[1].count == 2
            && groups[2].count == 2
            && separators[0] == "-"
            && separators[1] == "-"
    }

    private static func isIPv4(groups: [String], separators: [Character]) -> Bool {
        guard groups.count == 4, separators.allSatisfy({ $0 == "." }) else {
            return false
        }
        return groups.allSatisfy { group in
            guard group.count <= 3, let octet = Int(group) else {
                return false
            }
            return octet >= 0 && octet <= 255
        }
    }

    private static func isDottedVersion(groups: [String], separators: [Character]) -> Bool {
        guard separators.isEmpty == false, separators.allSatisfy({ $0 == "." }) else {
            return false
        }
        let digitCount = groups.reduce(0) { $0 + $1.count }
        if groups.count == 3, digitCount >= 10 {
            return false
        }
        return groups.count >= 2 && groups.count <= 4
    }

    private static func isPhoneSeparator(_ character: Character) -> Bool {
        character == " " || character == "." || character == "-"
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

    private static func isQueryKeyCharacter(_ character: Character) -> Bool {
        character.isLetter || character.isNumber || character == "_" || character == "-"
    }

    private static func isQueryValueCharacter(_ character: Character) -> Bool {
        character.isWhitespace == false && character != "&" && character != "#" && character != "\""
            && character != "'"
    }

    private static func isDigit(_ character: Character) -> Bool {
        character.isASCII && character.isNumber
    }

    private static func isTokenBoundary(before index: String.Index, in value: String) -> Bool {
        guard index > value.startIndex else {
            return true
        }
        return isBoundaryCharacter(value[value.index(before: index)])
    }

    private static func isTokenBoundary(after index: String.Index, in value: String) -> Bool {
        guard index < value.endIndex else {
            return true
        }
        return isBoundaryCharacter(value[index])
    }

    private static func isBoundaryCharacter(_ character: Character) -> Bool {
        character.isLetter == false && character.isNumber == false && character != "."
    }
}
