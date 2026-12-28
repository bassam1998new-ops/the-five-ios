import Foundation
import SwiftUI

/// What checking in needs from the phone. The app supplies the real parts; tests and the sample
/// server supply fakes, so the screens never touch a sensor or a vendor kit themselves.
public struct CheckinDevice: Sendable {
    public let location: any LocationReading
    public let face: any FaceChecking
    public let scanner: any CodeScanning

    public init(location: any LocationReading, face: any FaceChecking, scanner: any CodeScanning) {
        self.location = location
        self.face = face
        self.scanner = scanner
    }
}

public struct DeviceFix: Sendable, Equatable {
    public let latitude: Double
    public let longitude: Double
    public let accuracyMeters: Double
    public let takenAt: Date

    public init(latitude: Double, longitude: Double, accuracyMeters: Double, takenAt: Date) {
        self.latitude = latitude
        self.longitude = longitude
        self.accuracyMeters = accuracyMeters
        self.takenAt = takenAt
    }
}

public enum LocationFailure: Error, Sendable, Equatable {
    /// The person or the device's rules refuse location to this app.
    case denied
    /// Only an approximate location is allowed, which cannot place someone at work.
    case approximateOnly
    case unavailable
}

public protocol LocationReading: Sendable {
    /// Asks for permission first when the person has not answered yet.
    @MainActor func current() async -> Result<DeviceFix, LocationFailure>
}

/// The one-time pass for a face check. The keys are temporary and secret: never log or keep them.
public struct FaceSession: Sendable, Equatable {
    public let sessionID: String
    public let region: String
    public let accessKeyID: String
    public let secretAccessKey: String
    public let sessionToken: String
    public let expiration: Date

    public init(
        sessionID: String, region: String, accessKeyID: String, secretAccessKey: String, sessionToken: String,
        expiration: Date
    ) {
        self.sessionID = sessionID
        self.region = region
        self.accessKeyID = accessKeyID
        self.secretAccessKey = secretAccessKey
        self.sessionToken = sessionToken
        self.expiration = expiration
    }
}

/// Printing or dumping a pass never shows its keys.
extension FaceSession: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String {
        "FaceSession(redacted)"
    }

    public var debugDescription: String {
        description
    }

    public var customMirror: Mirror {
        Mirror(self, children: [:])
    }
}

/// How the camera part of a face check ended. It is never a pass: only the server decides that.
public enum FaceCheckEnd: Sendable, Equatable {
    case finished
    case cancelled
    case cameraDenied
    case failed
}

public protocol FaceChecking: Sendable {
    /// Asks for the camera when the person has not answered yet, before an attempt is spent.
    @MainActor func cameraAllowed() async -> Bool
    @MainActor func screen(
        _ session: FaceSession, language: String, onEnd: @escaping @MainActor (FaceCheckEnd) -> Void
    ) -> AnyView
}

public enum CodeScanEnd: Sendable, Equatable {
    case read(String)
    case cancelled
    case cameraDenied
    case unavailable
}

public protocol CodeScanning: Sendable {
    @MainActor func screen(language: String, onEnd: @escaping @MainActor (CodeScanEnd) -> Void) -> AnyView
}
