#if canImport(ImageIO)
import Foundation
import ImageIO

/// Turns a photo file into pixels. It reads every kind of picture the system can open, turns it the right
/// way up, and keeps a very large photo small enough to hold in memory.
enum ProofPicture {
    static let longestSide = 4096

    /// Nothing when the file is not a picture or cannot be decoded.
    static func decode(_ data: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
#endif
