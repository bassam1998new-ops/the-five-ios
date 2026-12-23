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

    private static func isURLLikeStart(_ value: String, at index: String.Index) -> Bool {
        let remainder = value[index...]
        if remainder.hasPrefix("https://") || remainder.hasPrefix("http://") {
            return true
        }
        guard value[index] == "/" else {
            return false
        }
        if index == value.startIndex {
            return true
        }
        let previous = value[value.index(before: index)]
        return previous.isWhitespace || previous == "\"" || previous == "'" || previous == "("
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
            if character.isWhitespace || character == "@" {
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
            if character.isWhitespace || character == "@" {
                break
            }
            if character == "." {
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
}
