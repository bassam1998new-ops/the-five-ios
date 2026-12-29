@testable import FeatureHR
import Foundation
import Testing

@Suite("Owned attendance proof input and export paths")
struct PrivateProofCopiesTests {
    @Test func rotationRejectsOldInputAndOutputWithoutRemovingBorrowedFilesOrTheNewGeneration() throws {
        let fileManager = FileManager.default
        let scope = fileManager.temporaryDirectory.appendingPathComponent(
            "proof-test-\(UUID().uuidString)",
            isDirectory: true
        )
        try fileManager.createDirectory(at: scope, withIntermediateDirectories: false)
        defer { try? fileManager.removeItem(at: scope) }
        let source = scope.appendingPathComponent(UUID().uuidString + ".mp4")
        let original = Data([1, 2, 3])
        try original.write(to: source)
        let owner = PrivateProofCopyOwner(root: scope.appendingPathComponent("owned", isDirectory: true))
        let old = owner.reserve()
        let copy = try owner.copy(source, for: old)
        let output = try owner.output(old)
        try Data([4, 5]).write(to: output)
        #expect(try owner.readOutput(old) == Data([4, 5]))
        #expect(owner.admits(copy))
        owner.removeAll()
        #expect(!fileManager.fileExists(atPath: copy.url.path) && !fileManager.fileExists(atPath: output.path))
        #expect(throws: CocoaError.self) { try owner.copy(source, for: old) }
        #expect(throws: CocoaError.self) { try owner.output(old) }
        #expect(throws: CocoaError.self) { try owner.readOutput(old) }
        #expect(try Data(contentsOf: source) == original)

        let fresh = owner.reserve()
        let freshCopy = try owner.copy(source, for: fresh)
        owner.retire(old)
        // Simulate a framework completing an old export late, not an app-owned creation path.
        try fileManager.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([8]).write(to: output)
        owner.removeOutput(old)
        #expect(!fileManager.fileExists(atPath: output.deletingLastPathComponent().path))
        #expect(owner.admits(freshCopy) && fileManager.fileExists(atPath: freshCopy.url.path))
        owner.retire(fresh)
        #expect(!fileManager.fileExists(atPath: freshCopy.url.path))
        #expect(try Data(contentsOf: source) == original)
    }

    @Test func anUnexpectedLinkedRootIsNeverFollowedOrRemoved() throws {
        let fileManager = FileManager.default
        let scope = fileManager.temporaryDirectory.appendingPathComponent(
            "proof-test-\(UUID().uuidString)",
            isDirectory: true
        )
        try fileManager.createDirectory(at: scope, withIntermediateDirectories: false)
        defer { try? fileManager.removeItem(at: scope) }
        let unrelated = scope.appendingPathComponent("unrelated", isDirectory: true)
        try fileManager.createDirectory(at: unrelated, withIntermediateDirectories: false)
        let marker = unrelated.appendingPathComponent("keep.mp4")
        try Data([9]).write(to: marker)
        let link = scope.appendingPathComponent("owned", isDirectory: true)
        try fileManager.createSymbolicLink(at: link, withDestinationURL: unrelated)
        let owner = PrivateProofCopyOwner(root: link)
        let lease = owner.reserve()
        #expect(throws: CocoaError.self) { try owner.store(Data([1]), extension: "jpg", for: lease) }
        owner.removeAll()
        #expect(try Data(contentsOf: marker) == Data([9]))
        #expect(try fileManager.destinationOfSymbolicLink(atPath: link.path) == unrelated.path)
    }
}
