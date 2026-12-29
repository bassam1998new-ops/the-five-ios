#if os(iOS)
@preconcurrency import AVFoundation
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Converts with the phone's own libraries. The result carries no location or camera details.
struct PhoneProofMedia: ProofConverting {
    func jpeg(at url: URL) async -> Result<Data, ProofFault> {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int
        else { return .failure(.unreadable) }
        return ProofPlan.photo(longestSide: max(width, height)) { side, quality in
            encode(source, side: side, quality: quality)
        }
    }

    /// Only the pixels are written, turned the right way up, so the original's metadata stays behind.
    private func encode(_ source: CGImageSource, side: Int, quality: Double) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: side,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        let settings: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: quality]
        CGImageDestinationAddImage(destination, image, settings as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    func mp4(at url: URL, using lease: ProofFileLease) async -> Result<Data, ProofFault> {
        let asset = AVURLAsset(url: url)
        guard let duration = try? await asset.load(.duration),
              let tracks = try? await asset.loadTracks(withMediaType: .video), !tracks.isEmpty
        else { return .failure(.unreadable) }
        let presets = [AVAssetExportPreset1280x720, AVAssetExportPreset960x540, AVAssetExportPreset640x480]
        return await ProofPlan.video(seconds: duration.seconds) { step in
            await export(asset, preset: presets[step], duration: duration, using: lease)
        }
    }

    private func export(
        _ asset: AVURLAsset, preset: String, duration: CMTime, using lease: ProofFileLease
    ) async -> Data? {
        let copies = PrivateProofCopies.owner
        guard !Task.isCancelled, let session = AVAssetExportSession(asset: asset, presetName: preset),
              let output = try? copies.output(lease) else { return nil }
        defer { copies.removeOutput(lease) }
        session.outputURL = output
        session.outputFileType = .mp4
        session.directoryForTemporaryFiles = output.deletingLastPathComponent()
        session.shouldOptimizeForNetworkUse = true
        session.metadata = []
        session.metadataItemFilter = .forSharing()
        let longest = CMTime(seconds: ProofLimits.videoSeconds.upperBound, preferredTimescale: 600)
        session.timeRange = CMTimeRange(start: .zero, duration: CMTimeMinimum(duration, longest))
        await session.export()
        guard session.status == .completed, !Task.isCancelled else { return nil }
        return try? copies.readOutput(lease)
    }
}
#endif
