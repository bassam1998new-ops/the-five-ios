import Foundation

/// Answer text is untrusted: it may only format words, and link to secure web pages.
enum DinaText {
    /// An image becomes its description, and a link that is not `https` becomes its words.
    static func sanitized(_ text: String) -> String {
        let link = /(!?)\[([^\[\]]*)\]\(([^()]*(?:\([^()]*\)[^()]*)*)\)/
        var result = text
        // Repeats because removing an image inside a link uncovers the link around it.
        for _ in 0 ..< 3 {
            result = result.replacing(link) { match in
                let target = match.output.3.trimmingCharacters(in: .whitespaces)
                let isSafe = match.output.1.isEmpty && target.lowercased().hasPrefix("https://")
                return isSafe ? String(match.output.0) : String(match.output.2)
            }
        }
        return result
    }

    static func attributed(_ line: String) -> AttributedString {
        let safe = sanitized(line)
        #if canImport(Darwin)
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        guard var value = try? AttributedString(markdown: safe, options: options) else {
            return AttributedString(safe)
        }
        // The parser finds links the check above cannot, such as bare or reference ones.
        for run in value.runs where run.link != nil && run.link?.scheme?.lowercased() != "https" {
            value[run.range].link = nil
        }
        return value
        #else
        return AttributedString(safe)
        #endif
    }

    /// The direction of the first letter, so each line of a mixed answer reads its own way.
    static func isRightToLeft(_ line: String) -> Bool? {
        for scalar in line.unicodeScalars where scalar.properties.isAlphabetic {
            switch scalar.value {
            case 0x0590 ... 0x08FF, 0xFB1D ... 0xFDFF, 0xFE70 ... 0xFEFF: return true
            default: return false
            }
        }
        return nil
    }

    static func lines(_ text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    }
}

/// A display-only, bounded Markdown block projection. It never treats model text as a command,
/// downloads images, or fabricates citations, workflow cards or tool activity.
struct DinaRichLine: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case paragraph, heading, list(String), quote, code, space
    }

    let kind: Kind
    let text: String
}

extension DinaText {
    static func richLines(_ text: String) -> [DinaRichLine] {
        var inCode = false
        var lines: [DinaRichLine] = []
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                inCode.toggle()
                continue
            }
            if inCode {
                lines.append(.init(kind: .code, text: line))
            } else if trimmed.isEmpty {
                if !lines.isEmpty, lines.last?.kind != .space {
                    lines.append(.init(kind: .space, text: ""))
                }
            } else {
                lines.append(richLine(trimmed))
            }
        }
        if lines.last?.kind == .space { lines.removeLast() }
        if lines.isEmpty, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return [.init(kind: .paragraph, text: text)]
        }
        return lines
    }

    private static func richLine(_ text: String) -> DinaRichLine {
        if let match = text.firstMatch(of: /^(#{1,6})\s+(.+)$/) {
            return .init(kind: .heading, text: String(match.output.2))
        }
        if let match = text.firstMatch(of: /^[-*+]\s+(.+)$/) {
            return .init(kind: .list("•"), text: String(match.output.1))
        }
        if let match = text.firstMatch(of: /^(\d{1,9}[.)])\s+(.+)$/) {
            return .init(kind: .list(String(match.output.1)), text: String(match.output.2))
        }
        if let match = text.firstMatch(of: /^>\s+(.+)$/) {
            return .init(kind: .quote, text: String(match.output.1))
        }
        return .init(kind: .paragraph, text: text)
    }
}
