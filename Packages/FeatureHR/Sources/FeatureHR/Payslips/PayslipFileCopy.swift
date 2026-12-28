import Foundation

/// The short-lived copy of one payslip that the system viewer and share sheet read: protected while it exists.
enum PayslipFileCopy {
    static var folder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("five-payslip", isDirectory: true)
    }

    /// The name is what the person sees when they share or save the file.
    static func write(_ data: Data, period: String) throws -> URL {
        remove()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("payslip-\(period).pdf", isDirectory: false)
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
