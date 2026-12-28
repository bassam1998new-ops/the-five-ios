#if canImport(ImageIO)
@testable import FeatureHR
import Foundation
import Testing

@Suite("Reading a proof photo")
struct ProofPictureTests {
    /// A valid picture with a five-colour palette, a kind that the system may refuse to prepare for display.
    private static let palettePicture = """
    iVBORw0KGgoAAAANSUhEUgAAADAAAABABAMAAACuDul1AAAAD1BMVEXW3ut4hqBKXIDyxGAoMEJQE5EbAAAAYElEQVR42mNgGB6A
    kYGBgYHBBUnkzwEGBgYGBiZcOlgg1D24AJMMA34doxKDS4IFi5gLA8MeEo16jykhiEMHI4MATJpIO/4zfMBh+XvyPLhnNDEMwpQo
    iFEeCSJTw9fnAI+zCWMaj9pfAAAAAElFTkSuQmCC
    """

    @Test func aPalettePictureIsRead() throws {
        let data = try #require(Data(base64Encoded: Self.palettePicture, options: .ignoreUnknownCharacters))
        let picture = try #require(ProofPicture.decode(data))
        #expect(picture.width == 48)
        #expect(picture.height == 64)
    }

    @Test func aFileThatIsNotAPictureIsRefused() {
        #expect(ProofPicture.decode(Data("not a picture".utf8)) == nil)
        #expect(ProofPicture.decode(Data()) == nil)
    }
}
#endif
