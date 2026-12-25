import Foundation

/// The copy of one proof video that the player reads: protected while it exists.
enum ProofVideoCopy {
    static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("five-proof", isDirectory: true)
    }

    static func write(_ data: Data) throws -> URL {
        remove()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("proof.mp4", isDirectory: false)
        var options: Data.WritingOptions = [.atomic]
        #if canImport(Darwin)
        options.insert(.completeFileProtection)
        #endif
        try data.write(to: file, options: options)
        return file
    }

    static func remove() {
        try? FileManager.default.removeItem(at: folder)
    }
}
