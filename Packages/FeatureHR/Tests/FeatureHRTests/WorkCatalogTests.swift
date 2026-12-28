import DesignSystem
import Foundation
import Testing

@Suite("Work tool words")
struct WorkCatalogTests {
    @Test(arguments: [
        "WorkTools", "Tasks", "Projects", "Calendar", "Assets", "Company", "Billing", "Support", "ReleaseNotes",
    ])
    func everyKeyIsWrittenInBothLanguages(table: String) throws {
        // Found by walking up, so it works from the package folder and from a combined checkout.
        let tail = "Sources/DesignSystem/Resources/\(table).xcstrings"
        var root = URL(fileURLWithPath: #filePath)
        var found: URL?
        while found == nil, root.pathComponents.count > 1 {
            root.deleteLastPathComponent()
            found = [tail, "DesignSystem/" + tail].map { root.appendingPathComponent($0) }
                .first { FileManager.default.fileExists(atPath: $0.path) }
        }
        let catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: #require(found))) as? [String: Any]
        let strings = try #require(catalog?["strings"] as? [String: Any])
        #expect(!strings.isEmpty)
        for key in strings.keys {
            let english = FiveFeatureLocalization.text(key, language: .english, table: table)
            let arabic = FiveFeatureLocalization.text(key, language: .arabic, table: table)
            #expect(english != key && arabic != key && english != arabic, "\(table) \(key)")
        }
    }
}
