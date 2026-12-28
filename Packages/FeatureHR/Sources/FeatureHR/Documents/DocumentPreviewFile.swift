import Foundation

/// Short-lived, individually owned preview folders. A launch/sign-out cleanup rotates the generation,
/// so in-flight responses from before cleanup cannot recreate a private copy.
enum DocumentPreviewFile {
    private static let owner = DocumentPreviewOwner(root: FileManager.default.temporaryDirectory
        .appendingPathComponent("five-documents", isDirectory: true))

    static func folder() -> URL {
        owner.folder()
    }

    static func write(_ data: Data, named name: String, in folder: URL) throws -> URL {
        try owner.write(data, named: name, in: folder)
    }

    static func removeAll() {
        owner.removeAll()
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

final class DocumentPreviewOwner: @unchecked Sendable {
    private let root: URL
    private let lock = NSLock()
    private var generation = UUID()

    init(root: URL) {
        self.root = root
    }

    private var current: URL {
        root.appendingPathComponent(generation.uuidString, isDirectory: true)
    }

    func folder() -> URL {
        lock.withLock { current.appendingPathComponent(UUID().uuidString, isDirectory: true) }
    }

    func write(_ data: Data, named name: String, in folder: URL) throws -> URL {
        try lock.withLock {
            guard folder.deletingLastPathComponent().standardizedFileURL == current.standardizedFileURL,
                  UUID(uuidString: folder.lastPathComponent) != nil
            else { throw CocoaError(.fileWriteNoPermission) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(DocumentPreviewFile.safeName(name), isDirectory: false)
            var options: Data.WritingOptions = [.atomic]
            #if canImport(Darwin)
            options.insert(.completeFileProtection)
            #endif
            try data.write(to: url, options: options)
            return url
        }
    }

    func removeAll() {
        lock.withLock {
            generation = UUID()
            try? FileManager.default.removeItem(at: root)
        }
    }
}
