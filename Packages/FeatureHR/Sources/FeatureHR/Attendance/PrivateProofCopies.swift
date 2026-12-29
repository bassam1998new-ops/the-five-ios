import Foundation

/// An input belongs to one reserved presentation and never to a provider's original URL.
struct ProofFileLease: Hashable, Sendable {
    fileprivate let owner: UUID
    fileprivate let generation: UUID
    let id: UUID
}

struct SelectedProofInput: Sendable {
    let lease: ProofFileLease
    let url: URL

    fileprivate init(lease: ProofFileLease, url: URL) {
        self.lease = lease
        self.url = url
    }
}

/// Only the attendance input/conversion tree is owned. No system picker or Files URL is removed.
enum PrivateProofCopies {
    static let owner = PrivateProofCopyOwner(root: FileManager.default.temporaryDirectory
        .appendingPathComponent("five-proof-inputs", isDirectory: true))

    static func removeAll() { owner.removeAll() }
}

/// All creation and retirement of owned paths is fenced by an exact generation and reservation.
/// Streaming a large chosen file does not hold the lock, and cannot recreate its unlinked path.
final class PrivateProofCopyOwner: @unchecked Sendable {
    private let root: URL
    private let manager = FileManager.default
    private let lock = NSLock()
    private let identity = UUID()
    private var generation = UUID()
    private var reserved: Set<ProofFileLease> = []

    init(root: URL) {
        self.root = root
    }

    func reserve() -> ProofFileLease {
        lock.withLock {
            let lease = ProofFileLease(owner: identity, generation: generation, id: UUID())
            reserved.insert(lease)
            return lease
        }
    }

    func isCurrent(_ lease: ProofFileLease) -> Bool {
        lock.withLock { owns(lease) }
    }

    private func owns(_ lease: ProofFileLease) -> Bool {
        lease.owner == identity && lease.generation == generation && reserved.contains(lease)
    }

    private func directory(_ lease: ProofFileLease) -> URL {
        root.appendingPathComponent(lease.generation.uuidString, isDirectory: true)
            .appendingPathComponent(lease.id.uuidString, isDirectory: true)
    }

    private func require(_ lease: ProofFileLease) throws {
        guard owns(lease) else { throw CocoaError(.fileWriteNoPermission) }
    }

    private func kind(_ url: URL) -> FileAttributeType? {
        (try? manager.attributesOfItem(atPath: url.path)[.type]) as? FileAttributeType
    }

    private func attributes(directory: Bool) -> [FileAttributeKey: Any] {
        var values: [FileAttributeKey: Any] = [.posixPermissions: directory ? 0o700 : 0o600]
        #if os(iOS)
        values[.protectionKey] = FileProtectionType.complete
        #endif
        return values
    }

    private func ensureDirectory(_ url: URL) throws {
        if kind(url) == nil {
            try manager.createDirectory(
                at: url,
                withIntermediateDirectories: false,
                attributes: attributes(directory: true)
            )
        }
        guard kind(url) == .typeDirectory else { throw CocoaError(.fileWriteNoPermission) }
        try manager.setAttributes(attributes(directory: true), ofItemAtPath: url.path)
    }

    private func ownedDirectory(_ lease: ProofFileLease) -> Bool {
        lease.owner == identity && kind(root) == .typeDirectory
            && kind(directory(lease).deletingLastPathComponent()) == .typeDirectory
            && kind(directory(lease)) == .typeDirectory
    }

    private func liveDirectory(_ lease: ProofFileLease) -> Bool {
        owns(lease) && ownedDirectory(lease)
    }

    private func inputFile(
        _ lease: ProofFileLease, extension suffix: String
    ) throws -> (SelectedProofInput, FileHandle) {
        try lock.withLock {
            try require(lease)
            let folder = directory(lease)
            try ensureDirectory(root)
            try ensureDirectory(folder.deletingLastPathComponent())
            try ensureDirectory(folder)
            let safe = suffix.range(of: #"^[a-zA-Z0-9]{1,10}$"#, options: .regularExpression) != nil ? suffix : "bin"
            let url = folder.appendingPathComponent("input.\(safe)", isDirectory: false)
            // The presentation reserves exactly one input; a second callback cannot overwrite it.
            guard try manager.contentsOfDirectory(atPath: folder.path).isEmpty,
                  manager.createFile(atPath: url.path, contents: nil, attributes: attributes(directory: false))
            else { throw CocoaError(.fileWriteNoPermission) }
            return try (SelectedProofInput(lease: lease, url: url), FileHandle(forWritingTo: url))
        }
    }

    /// The source is borrowed, including selected Files/security-scoped and Photos provider files.
    /// Neither the original URL nor any of its ancestors is ever deleted.
    func copy(_ source: URL, for lease: ProofFileLease, securityScoped: Bool = false) throws -> SelectedProofInput {
        guard isCurrent(lease) else { throw CocoaError(.fileWriteNoPermission) }
        #if canImport(Darwin)
        let scoped = securityScoped && source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        #endif
        let (input, target) = try inputFile(lease, extension: source.pathExtension)
        defer { try? target.close() }
        let reader = try FileHandle(forReadingFrom: source)
        defer { try? reader.close() }
        while isCurrent(lease), let chunk = try reader.read(upToCount: 1024 * 1024), !chunk.isEmpty {
            try target.write(contentsOf: chunk)
        }
        guard admits(input) else { throw CocoaError(.fileWriteNoPermission) }
        return input
    }

    func store(_ data: Data, extension suffix: String, for lease: ProofFileLease) throws -> SelectedProofInput {
        let (input, target) = try inputFile(lease, extension: suffix)
        defer { try? target.close() }
        try target.write(contentsOf: data)
        guard admits(input) else { throw CocoaError(.fileWriteNoPermission) }
        return input
    }

    func admits(_ input: SelectedProofInput) -> Bool {
        lock.withLock {
            liveDirectory(input.lease)
                && input.url.deletingLastPathComponent().standardizedFileURL == directory(input.lease)
                .standardizedFileURL
                && input.url.lastPathComponent.hasPrefix("input.") && kind(input.url) == .typeRegular
        }
    }

    /// AVFoundation writes its output to this already reserved, file-protected directory.
    /// Neither conversion nor its callback can recreate a missing generation or selection folder.
    func output(_ lease: ProofFileLease) throws -> URL {
        try lock.withLock {
            guard liveDirectory(lease) else { throw CocoaError(.fileWriteNoPermission) }
            let url = outputPath(lease)
            if kind(url) != nil { throw CocoaError(.fileWriteFileExists) }
            return url
        }
    }

    private func outputPath(_ lease: ProofFileLease) -> URL {
        directory(lease).appendingPathComponent("converted.mp4", isDirectory: false)
    }

    func readOutput(_ lease: ProofFileLease) throws -> Data {
        try lock.withLock {
            let url = outputPath(lease)
            guard liveDirectory(lease), kind(url) == .typeRegular else {
                throw CocoaError(.fileReadNoPermission)
            }
            try manager.setAttributes(attributes(directory: false), ofItemAtPath: url.path)
            return try Data(contentsOf: url)
        }
    }

    func removeOutput(_ lease: ProofFileLease) {
        lock.withLock {
            guard ownedDirectory(lease) else { return }
            // If a native converter finishes after retirement, only its own exact old
            // directory may be discarded. Neither this method nor conversion creates a folder.
            let path = owns(lease) ? outputPath(lease) : directory(lease)
            try? manager.removeItem(at: path)
        }
    }

    func retire(_ lease: ProofFileLease) {
        lock.withLock {
            let wasLive = liveDirectory(lease)
            guard reserved.remove(lease) != nil, wasLive else { return }
            try? manager.removeItem(at: directory(lease))
        }
    }

    func removeAll() {
        lock.withLock {
            generation = UUID()
            reserved.removeAll()
            guard kind(root) == .typeDirectory else { return }
            try? manager.removeItem(at: root)
        }
    }
}
