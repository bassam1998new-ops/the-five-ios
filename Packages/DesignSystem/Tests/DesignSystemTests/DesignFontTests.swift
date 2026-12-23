import CoreText
@testable import DesignSystem
import Foundation
import Testing

struct DesignFontTests {
    @Test func registerAllIsIdempotentAndResolvesEveryFace() throws {
        DesignFonts.registerAll()
        DesignFonts.registerAll()

        let urls = DesignFonts.bundledFontURLs()
        let names = Set(urls.map(\.lastPathComponent))
        #expect(names == Set(DesignFonts.bundledFileNames))
        #expect(urls.count == 15)

        var totalBytes = 0
        for url in urls {
            let values = try url.resourceValues(forKeys: [.fileSizeKey])
            let size = try #require(values.fileSize)
            totalBytes += size
            let graphicsFont = try #require(DesignFonts.graphicsFont(at: url))
            let embeddedName = try #require(graphicsFont.postScriptName as String?)
            #expect(DesignFonts.resolvedPostScriptName(embeddedName) == embeddedName)
        }

        #expect(totalBytes > 0)
        #expect(totalBytes < 4 * 1024 * 1024)

        for face in DesignFonts.faces {
            let resolved = try #require(DesignFonts.resolvedPostScriptName(face.postScriptName))
            #expect(resolved == face.postScriptName)
            let created = CTFontCreateWithName(face.postScriptName as CFString, 16, nil)
            #expect((CTFontCopyPostScriptName(created) as String) == face.postScriptName)
        }
    }
}
