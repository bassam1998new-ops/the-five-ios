import Foundation

/// The system viewer and share sheet read one individually owned, short-lived protected copy.
/// A global launch/sign-out cleanup rotates the generation before removing app-owned files.
enum PayslipFileCopy {
    private static let root = FileManager.default.temporaryDirectory.appendingPathComponent(
        "five-payslip",
        isDirectory: true
    )
    private static let owner = DocumentPreviewOwner(root: root)

    static func folder() -> URL { owner.folder() }

    /// The name is what the person sees when they explicitly save or share the file.
    static func write(_ data: Data, period: String, in folder: URL) throws -> URL {
        try owner.write(data, named: "payslip-\(period).pdf", in: folder)
    }

    /// Only this preview's folder; never another preview or a copy saved outside the app's root.
    static func remove(_ folder: URL) {
        let generation = folder.deletingLastPathComponent()
        guard generation.deletingLastPathComponent().standardizedFileURL == root.standardizedFileURL,
              UUID(uuidString: generation.lastPathComponent) != nil, UUID(uuidString: folder.lastPathComponent) != nil
        else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    /// Used only by the app-wide launch/sign-out cleanup.
    static func remove() {
        owner.removeAll()
    }
}
