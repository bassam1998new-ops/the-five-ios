import AVFoundation
import CoreContracts
import DesignSystem
import FaceLiveness
import SwiftUI

/// The face check, run by Amazon's kit with the one-time keys the server handed out. The keys live
/// only as long as this screen: they are never stored or logged, and Amplify is not configured.
public struct AmazonFaceCheck: FaceChecking {
    public init() {}

    @MainActor
    public func cameraAllowed() async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: .video)
        default: false
        }
    }

    @MainActor
    public func screen(
        _ session: FaceSession, language: String, onEnd: @escaping @MainActor (FaceCheckEnd) -> Void
    ) -> AnyView {
        AnyView(FaceScreen(session: session, language: language, onEnd: onEnd))
    }
}

private struct FaceScreen: View {
    let session: FaceSession
    let language: String
    let onEnd: @MainActor (FaceCheckEnd) -> Void
    @State private var isPresented = true

    var body: some View {
        FaceLivenessDetectorView(
            sessionID: session.sessionID,
            credentialsProvider: OneTimeKeys(session: session),
            region: session.region,
            isPresented: $isPresented,
            onCompletion: { result in
                let end: FaceCheckEnd = switch result {
                case .success: .finished
                case .failure(.userCancelled): .cancelled
                case .failure(.cameraPermissionDenied): .cameraDenied
                case .failure: .failed
                }
                Task { @MainActor in onEnd(end) }
            }
        )
        .faceLivenessDetectorLocalizedStrings { [language] key, fallback in
            let app = FiveAppLanguage(rawValue: language) ?? .english
            let text = FiveFeatureLocalization.text(key, language: app, table: "Checkin")
            return text == key ? fallback : text
        }
    }
}

private struct OneTimeKeys: AWSCredentialsProvider {
    let session: FaceSession

    func fetchAWSCredentials() async throws -> AWSCredentials {
        Keys(session: session)
    }
}

private struct Keys: AWSTemporaryCredentials {
    let session: FaceSession

    var accessKeyId: String {
        session.accessKeyID
    }

    var secretAccessKey: String {
        session.secretAccessKey
    }

    var sessionToken: String {
        session.sessionToken
    }

    var expiration: Date {
        session.expiration
    }
}
