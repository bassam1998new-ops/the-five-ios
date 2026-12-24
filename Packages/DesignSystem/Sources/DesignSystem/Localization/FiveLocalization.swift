import Foundation
import SwiftUI

public enum FiveAppLanguage: String, CaseIterable, Hashable, Sendable {
    case english = "en"
    case arabic = "ar"

    /// UI language only; never infer the workspace’s timezone, currency or permissions from this.
    public var locale: Locale {
        Locale(identifier: rawValue)
    }

    public var layoutDirection: LayoutDirection {
        self == .arabic ? .rightToLeft : .leftToRight
    }
}

public enum FiveLocalization {
    /// Select the app's language explicitly instead of relying on the device language.
    public static func text(_ key: String, language: FiveAppLanguage) -> String {
        exactText(key, language: language) ?? exactText(key, language: .english) ?? key
    }

    static func exactText(_ key: String, language: FiveAppLanguage) -> String? {
        if let bundle = nativeBundle(language: language) {
            let value = bundle.localizedString(forKey: key, value: key, table: "EmployeeJourney")
            if value != key, !value.isEmpty {
                return value
            }
        }
        #if DEBUG
        // SwiftPM command-line builds may copy the catalog without invoking Xcode's catalog compiler.
        // This reads the same source for unit tests; the app's installed bundle must contain both lproj tables.
        return portableCatalog?.strings[key]?.localizations[language.rawValue]?.stringUnit.value
        #else
        return nil
        #endif
    }

    public static func hasCompiledCatalog(language: FiveAppLanguage) -> Bool {
        nativeBundle(language: language)?.url(forResource: "EmployeeJourney", withExtension: "strings") != nil
    }

    static func keys(language: FiveAppLanguage) -> Set<String> {
        if let strings = compiledStrings(language: language) {
            return Set(strings.keys)
        }
        #if DEBUG
        return Set(portableCatalog?.strings.compactMap { key, entry in
            entry.localizations[language.rawValue]?.stringUnit.value.isEmpty == false ? key : nil
        } ?? [])
        #else
        return []
        #endif
    }

    private static func compiledStrings(language: FiveAppLanguage) -> [String: String]? {
        guard let url = nativeBundle(language: language)?.url(forResource: "EmployeeJourney", withExtension: "strings")
        else { return nil }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: String]
    }

    private static func nativeBundle(language: FiveAppLanguage) -> Bundle? {
        guard let resources = Bundle.module.resourceURL else {
            return nil
        }
        return Bundle(url: resources.appendingPathComponent("\(language.rawValue).lproj", isDirectory: true))
    }

    #if DEBUG
    private struct PortableStringUnit: Decodable, Sendable {
        let value: String
    }

    private struct PortableLocalization: Decodable, Sendable {
        let stringUnit: PortableStringUnit
    }

    private struct PortableEntry: Decodable, Sendable {
        let localizations: [String: PortableLocalization]
    }

    private struct PortableCatalog: Decodable, Sendable {
        let strings: [String: PortableEntry]
    }

    private static let portableCatalog: PortableCatalog? = {
        guard let url = Bundle.module.url(forResource: "EmployeeJourney", withExtension: "xcstrings"),
              let data = try? Data(contentsOf: url)
        else {
            return nil
        }
        return try? JSONDecoder().decode(PortableCatalog.self, from: data)
    }()
    #endif
}
