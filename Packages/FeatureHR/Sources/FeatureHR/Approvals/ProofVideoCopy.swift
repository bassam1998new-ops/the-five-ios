import Foundation

/// The copy of one proof video that the player reads: protected while it exists.
enum ProofVideoCopy {
    static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("five-proof", isDirectory: true)
    }

    static func write(_ data: Data, in copyFolder: URL) throws -> URL {
        remove(copyFolder)
        try FileManager.default.createDirectory(at: copyFolder, withIntermediateDirectories: true)
        let file = copyFolder.appendingPathComponent("proof.mp4", isDirectory: false)
        var options: Data.WritingOptions = [.atomic]
        #if canImport(Darwin)
        options.insert(.completeFileProtection)
        #endif
        try data.write(to: file, options: options)
        return file
    }

    static func remove(_ copyFolder: URL) {
        try? FileManager.default.removeItem(at: copyFolder)
        // Keep other admitted previews; the last copy also removes its empty container.
        if (try? FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty) == true {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    static func remove() {
        try? FileManager.default.removeItem(at: folder)
    }
}
