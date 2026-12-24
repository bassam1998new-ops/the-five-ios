@testable import DesignSystem
import Foundation

enum TokenFixture {
    static var tokensURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures/tokens.json")
    }

    static var colorsXcassetsURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/DesignSystem/Resources/Colors.xcassets")
    }

    static var designSystemRootURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
    }

    static var appShellRootURL: URL {
        designSystemRootURL
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("AppShell")
    }

    static func loadTokens() throws -> [String: Any] {
        let data = try Data(contentsOf: tokensURL)
        let object = try JSONSerialization.jsonObject(with: data)
        guard let dictionary = object as? [String: Any] else {
            throw TokenFixtureError.invalidJSON
        }
        return dictionary
    }
}

enum TokenFixtureError: Error {
    case invalidJSON
}

struct ParsedColor: Equatable {
    var red: Int
    var green: Int
    var blue: Int
    var alpha: Double

    var srgb: FiveSRGB {
        FiveSRGB(red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255, alpha: alpha)
    }
}

enum ColorParser {
    static func parse(_ value: String) -> ParsedColor? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("#"), trimmed.count == 7 {
            let hex = String(trimmed.dropFirst())
            guard
                let red = Int(hex.prefix(2), radix: 16),
                let green = Int(hex.dropFirst(2).prefix(2), radix: 16),
                let blue = Int(hex.suffix(2), radix: 16)
            else {
                return nil
            }
            return ParsedColor(red: red, green: green, blue: blue, alpha: 1)
        }
        let pattern = #"rgba\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*([0-9.]+)\s*\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else {
            return nil
        }
        let range = NSRange(trimmed.startIndex ..< trimmed.endIndex, in: trimmed)
        guard let match = regex.firstMatch(in: trimmed, range: range), match.numberOfRanges == 5 else {
            return nil
        }
        func intValue(_ index: Int) -> Int? {
            guard let range = Range(match.range(at: index), in: trimmed) else {
                return nil
            }
            return Int(trimmed[range])
        }
        func doubleValue(_ index: Int) -> Double? {
            guard let range = Range(match.range(at: index), in: trimmed) else {
                return nil
            }
            return Double(trimmed[range])
        }
        guard
            let red = intValue(1),
            let green = intValue(2),
            let blue = intValue(3),
            let alpha = doubleValue(4)
        else {
            return nil
        }
        return ParsedColor(red: red, green: green, blue: blue, alpha: alpha)
    }
}

enum AssetCatalog {
    static func colorSetNames() throws -> [String] {
        let contents = try FileManager.default.contentsOfDirectory(
            at: TokenFixture.colorsXcassetsURL,
            includingPropertiesForKeys: nil
        )
        return contents
            .filter { $0.pathExtension == "colorset" }
            .map { $0.deletingPathExtension().lastPathComponent }
            .sorted()
    }

    static func appearances(named name: String) throws -> (light: ParsedColor, dark: ParsedColor) {
        let url = TokenFixture.colorsXcassetsURL
            .appendingPathComponent("\(name).colorset")
            .appendingPathComponent("Contents.json")
        let data = try Data(contentsOf: url)
        let object = try JSONSerialization.jsonObject(with: data)
        guard
            let dictionary = object as? [String: Any],
            let colors = dictionary["colors"] as? [[String: Any]]
        else {
            throw TokenFixtureError.invalidJSON
        }
        var light: ParsedColor?
        var dark: ParsedColor?
        for entry in colors {
            guard let parsed = parseEntry(entry) else {
                continue
            }
            let appearances = entry["appearances"] as? [[String: String]] ?? []
            let isDark = appearances.contains { $0["appearance"] == "luminosity" && $0["value"] == "dark" }
            let isHighContrast = appearances.contains { $0["appearance"] == "contrast" }
            if isHighContrast {
                continue
            }
            if isDark {
                dark = parsed
            } else if appearances.isEmpty {
                light = parsed
            }
        }
        guard let light, let dark else {
            throw TokenFixtureError.invalidJSON
        }
        return (light, dark)
    }

    private static func parseEntry(_ entry: [String: Any]) -> ParsedColor? {
        guard
            let color = entry["color"] as? [String: Any],
            let components = color["components"] as? [String: String],
            let red = parseComponent(components["red"]),
            let green = parseComponent(components["green"]),
            let blue = parseComponent(components["blue"]),
            let alphaString = components["alpha"],
            let alpha = Double(alphaString)
        else {
            return nil
        }
        return ParsedColor(red: red, green: green, blue: blue, alpha: alpha)
    }

    private static func parseComponent(_ raw: String?) -> Int? {
        guard let raw else {
            return nil
        }
        if raw.hasPrefix("0x") {
            return Int(raw.dropFirst(2), radix: 16)
        }
        if let value = Double(raw) {
            return Int((value * 255).rounded())
        }
        return nil
    }
}

enum TokenSemantics {
    static func flatten(_ node: Any, prefix: String = "") -> [String: String] {
        var output: [String: String] = [:]
        if let dictionary = node as? [String: Any] {
            if let type = dictionary["$type"] as? String, type == "color", let value = dictionary["$value"] as? String {
                output[prefix] = value
                return output
            }
            for (key, value) in dictionary where !key.hasPrefix("$") {
                let next: String = if prefix.isEmpty {
                    key
                } else if key == "bg" || key == "fg" {
                    prefix + key.prefix(1).uppercased() + key.dropFirst()
                } else {
                    prefix + key.prefix(1).uppercased() + key.dropFirst()
                }
                if let array = value as? [Any] {
                    for (index, item) in array.enumerated() {
                        output.merge(flatten(item, prefix: "\(next)\(index)")) { _, new in new }
                    }
                } else {
                    output.merge(flatten(value, prefix: next)) { _, new in new }
                }
            }
        }
        return output
    }
}
