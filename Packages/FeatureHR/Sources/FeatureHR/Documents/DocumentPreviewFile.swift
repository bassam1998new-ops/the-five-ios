import Foundation

/// The short-lived copy a preview needs: protected while it exists, never kept.
enum DocumentPreviewFile {
    static var root: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("five-documents", isDirectory: true)
    }

    static func folder() -> URL {
        root.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    /// Clears copies left by an earlier run before writing the new one.
    static func write(_ data: Data, named name: String, in folder: URL) throws -> URL {
        try? FileManager.default.removeItem(at: root)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(safeName(name), isDirectory: false)
        var options: Data.WritingOptions = [.atomic]
        #if canImport(Darwin)
        options.insert(.completeFileProtection)
        #endif
        try data.write(to: url, options: options)
        return url
    }

    /// The server's file name is only a label: it can never leave the folder.
    static func safeName(_ name: String) -> String {
        let cleaned = String(name.map { character in
            character.isNewline || "/\\:".contains(character) || character.asciiValue == 0 ? "-" : character
        })
        let ext = (cleaned as NSString).pathExtension
        let base = (cleaned as NSString).deletingPathExtension
            .trimmingCharacters(in: CharacterSet(charactersIn: ". ").union(.controlCharacters))
        let stem = base.isEmpty ? "document" : String(base.prefix(60))
        return ext.isEmpty ? stem : "\(stem).\(ext.prefix(8))"
    }
}
