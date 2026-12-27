import Foundation

/// The short-lived copy of the pay table that the share sheet reads: protected while it exists.
/// The page removes it when the sheet closes; the app also removes it at launch and on sign-out,
/// for the case where it was stopped while the sheet was open.
public enum PayrollExportFile {
    static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("five-payroll-export", isDirectory: true)
    }

    static func write(_ data: Data, period: String) throws -> URL {
        let own = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)
        let file = own.appendingPathComponent("payroll-\(period).csv", isDirectory: false)
        var options: Data.WritingOptions = [.atomic]
        #if canImport(Darwin)
        options.insert(.completeFileProtection)
        #endif
        do {
            try data.write(to: file, options: options)
            return file
        } catch {
            try? FileManager.default.removeItem(at: own)
            throw error
        }
    }

    /// A disappearing run may remove its copy, never another run's open share.
    static func remove(file: URL) {
        let own = file.standardizedFileURL.deletingLastPathComponent()
        guard own.deletingLastPathComponent().path == folder.standardizedFileURL.path,
              UUID(uuidString: own.lastPathComponent) != nil else { return }
        try? FileManager.default.removeItem(at: own)
    }

    public static func remove() {
        try? FileManager.default.removeItem(at: folder)
    }
}
