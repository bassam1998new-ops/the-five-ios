import Foundation

/// Explicitly named catalogs for independent feature work. The installed app must use
/// Xcode-compiled resources; the DEBUG fallback reads the same source for SwiftPM tests.
public enum FiveFeatureLocalization {
    public static func text(_ key: String, language: FiveAppLanguage, table: String) -> String {
        exactText(key, language: language, table: table)
            ?? exactText(key, language: .english, table: table) ?? key
    }

    public static func hasCompiledCatalog(language: FiveAppLanguage, table: String) -> Bool {
        localizedBundle(language)?.url(forResource: table, withExtension: "strings") != nil
    }

    static func exactText(_ key: String, language: FiveAppLanguage, table: String) -> String? {
        if let bundle = localizedBundle(language) {
            let value = bundle.localizedString(forKey: key, value: key, table: table)
            if value != key, !value.isEmpty {
                return value
            }
        }
        #if DEBUG
        return portableCatalogs[table]?.strings[key]?.localizations[language.rawValue]?.stringUnit.value
        #else
        return nil
        #endif
    }

    static func keys(language: FiveAppLanguage, table: String) -> Set<String> {
        if let strings = compiledStrings(language: language, table: table) {
            return Set(strings.keys)
        }
        #if DEBUG
        return Set(portableCatalogs[table]?.strings.compactMap { key, entry in
            entry.localizations[language.rawValue]?.stringUnit.value.isEmpty == false ? key : nil
        } ?? [])
        #else
        return []
        #endif
    }

    private static func compiledStrings(language: FiveAppLanguage, table: String) -> [String: String]? {
        guard let url = localizedBundle(language)?.url(forResource: table, withExtension: "strings"),
              let data = try? Data(contentsOf: url)
        else { return nil }
        return (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: String]
    }

    private static func localizedBundle(_ language: FiveAppLanguage) -> Bundle? {
        guard let resources = Bundle.module.resourceURL else { return nil }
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

    private static let portableCatalogs: [String: PortableCatalog] = {
        let urls = Bundle.module.urls(forResourcesWithExtension: "xcstrings", subdirectory: nil) ?? []
        var result: [String: PortableCatalog] = [:]
        for url in urls {
            guard let data = try? Data(contentsOf: url),
                  let catalog = try? JSONDecoder().decode(PortableCatalog.self, from: data)
            else { continue }
            result[url.deletingPathExtension().lastPathComponent] = catalog
        }
        return result
    }()
    #endif
}
