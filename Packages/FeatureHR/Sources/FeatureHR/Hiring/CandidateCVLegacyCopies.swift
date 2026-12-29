import Foundation

/// Older versions stored explicitly opened CVs directly in an app-owned temporary folder.
/// Only their two known immediate file labels qualify; never guess the purpose of arbitrary UUID files.
enum CandidateCVLegacyCopies {
    private static let prefix = "five-cv-"
    private static let filenames = ["CV.pdf", "CV.docx"]

    static func removeAll(in root: URL = FileManager.default.temporaryDirectory) {
        let manager = FileManager.default
        guard let owner = ownerID(root, manager: manager),
              let entries = try? manager.contentsOfDirectory(
                  at: root, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]
              ) else { return }
        let canonicalRoot = root.resolvingSymlinksInPath().standardizedFileURL
        for folder in entries where isLegacyFolder(folder) {
            guard let values = try? folder.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
                  values.isDirectory == true, values.isSymbolicLink == false,
                  folder.resolvingSymlinksInPath().deletingLastPathComponent().standardizedFileURL == canonicalRoot,
                  ownerID(folder, manager: manager) == owner else { continue }
            for name in filenames {
                removeOwnedFile(folder.appendingPathComponent(name), owner: owner, manager: manager)
            }
        }
    }

    private static func isLegacyFolder(_ folder: URL) -> Bool {
        let name = folder.lastPathComponent
        guard name.hasPrefix(prefix), let id = UUID(uuidString: String(name.dropFirst(prefix.count)))
        else { return false }
        return name == prefix + id.uuidString
    }

    private static func ownerID(_ url: URL, manager: FileManager) -> NSNumber? {
        (try? manager.attributesOfItem(atPath: url.path))?[.ownerAccountID] as? NSNumber
    }

    private static func removeOwnedFile(_ url: URL, owner: NSNumber, manager: FileManager) {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink == false,
              ownerID(url, manager: manager) == owner else { return }
        // No recursive directory removal: unexpected files, directories and aliases stay untouched.
        try? manager.removeItem(at: url)
    }
}
