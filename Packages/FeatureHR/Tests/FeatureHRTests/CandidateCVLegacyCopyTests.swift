@testable import FeatureHR
import Foundation
import Testing

@Suite("Legacy candidate CV private-copy cleanup")
struct CandidateCVLegacyCopyTests {
    @Test func onlyOwnedKnownImmediateRegularFilesAreRemoved() throws {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        let legacy = root.appendingPathComponent("five-cv-" + UUID().uuidString, isDirectory: true)
        let second = root.appendingPathComponent("five-cv-" + UUID().uuidString, isDirectory: true)
        let other = root.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let alias = root.appendingPathComponent("five-cv-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: legacy, withIntermediateDirectories: false)
        try manager.createDirectory(at: second, withIntermediateDirectories: false)
        try manager.createDirectory(at: other, withIntermediateDirectories: false)
        try manager.createSymbolicLink(at: alias, withDestinationURL: other)
        let cv = legacy.appendingPathComponent("CV.pdf")
        let docx = second.appendingPathComponent("CV.docx")
        let unexpectedDirectory = second.appendingPathComponent("CV.pdf", isDirectory: true)
        try manager.createDirectory(at: unexpectedDirectory, withIntermediateDirectories: false)
        let unrelated = legacy.appendingPathComponent("example.pdf")
        let outside = other.appendingPathComponent("CV.pdf")
        let linked = legacy.appendingPathComponent("CV.docx")
        let raw = root.appendingPathComponent(UUID().uuidString + ".mp4")
        for file in [cv, docx, unrelated, outside, raw] {
            try Data("synthetic".utf8).write(to: file)
        }
        try manager.createSymbolicLink(at: linked, withDestinationURL: outside)

        CandidateCVLegacyCopies.removeAll(in: root)

        #expect(!manager.fileExists(atPath: cv.path))
        #expect(!manager.fileExists(atPath: docx.path))
        for file in [legacy, second, unexpectedDirectory, unrelated, other, outside, alias, linked, raw] {
            #expect(manager.fileExists(atPath: file.path))
        }
    }
}
