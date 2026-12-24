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
