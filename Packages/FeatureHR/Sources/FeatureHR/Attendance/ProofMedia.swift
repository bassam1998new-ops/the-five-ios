import Foundation

/// What the server takes as proof. The phone makes every file fit before it is uploaded.
enum ProofLimits {
    static let photoBytes = 8 * 1024 * 1024
    static let photoSide = 4096
    static let videoBytes = 20 * 1024 * 1024
    static let videoSeconds = 1.0 ... 30.0
    /// A recording stopped at the longest length can run a few frames over. Those are cut off.
    static let videoSlack = 0.5
}

/// Why a chosen photo or video cannot be sent. The raw value is the copy key that says so.
enum ProofFault: String, Error {
    case unreadable = "proof.unreadable"
    case photoTooLarge = "proof.photo.tooLarge"
    case videoTooShort = "proof.video.short"
    case videoTooLong = "proof.video.long"
    case videoTooLarge = "proof.video.tooLarge"
    case videoNotConverted = "proof.video.convert"
}

/// Turns what the person chose into a file the server takes: a JPEG or an MP4, with no location in it.
protocol ProofConverting: Sendable {
    func jpeg(at url: URL) async -> Result<Data, ProofFault>
    func mp4(at url: URL, using lease: ProofFileLease) async -> Result<Data, ProofFault>
}

/// The choices a converter makes, apart from the phone's media libraries.
enum ProofPlan {
    private static let qualities = [0.85, 0.7, 0.55]
    private static let smallestSide = 512

    /// The largest picture that fits: first at lower quality, then with fewer pixels.
    static func photo(
        longestSide: Int, encode: (_ side: Int, _ quality: Double) -> Data?
    ) -> Result<Data, ProofFault> {
        var side = min(longestSide, ProofLimits.photoSide)
        repeat {
            for quality in qualities {
                guard let data = encode(side, quality), !data.isEmpty else { return .failure(.unreadable) }
                if data.count <= ProofLimits.photoBytes {
                    return .success(data)
                }
            }
            side = side * 3 / 4
        } while side >= smallestSide
        return .failure(.photoTooLarge)
    }

    /// - Parameter export: makes an MP4 at step 0, 1 or 2, each smaller than the one before.
    static func video(
        seconds: Double, export: @Sendable (_ step: Int) async -> Data?
    ) async -> Result<Data, ProofFault> {
        guard seconds.isFinite, seconds >= ProofLimits.videoSeconds.lowerBound else {
            return .failure(.videoTooShort)
        }
        guard seconds <= ProofLimits.videoSeconds.upperBound + ProofLimits.videoSlack else {
            return .failure(.videoTooLong)
        }
        for step in 0 ..< 3 {
            guard let data = await export(step), !data.isEmpty else { return .failure(.videoNotConverted) }
            if data.count <= ProofLimits.videoBytes {
                return .success(data)
            }
        }
        return .failure(.videoTooLarge)
    }
}

/// The phone's converter. Elsewhere there is no media library, so nothing can be read.
enum ProofMedia {
    static var phone: any ProofConverting {
        #if os(iOS)
        PhoneProofMedia()
        #else
        NoProofMedia()
        #endif
    }
}

#if !os(iOS)
private struct NoProofMedia: ProofConverting {
    func jpeg(at _: URL) async -> Result<Data, ProofFault> {
        .failure(.unreadable)
    }

    func mp4(at _: URL, using _: ProofFileLease) async -> Result<Data, ProofFault> {
        .failure(.unreadable)
    }
}
#endif
