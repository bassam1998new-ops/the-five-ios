#if DEBUG
import CoreContracts
import DesignSystem
import SwiftUI

/// Stands in for the phone with the sample server: a fixed place, a face check that only asks, and a
/// sample office code. It never exists in a release build.
public extension CheckinDevice {
    static let preview = CheckinDevice(location: PreviewLocation(), face: PreviewFace(), scanner: PreviewScanner())
}

private struct PreviewLocation: LocationReading {
    @MainActor
    func current() async -> Result<DeviceFix, LocationFailure> {
        .success(DeviceFix(latitude: 0, longitude: 0, accuracyMeters: 12, takenAt: Date()))
    }
}

private struct PreviewFace: FaceChecking {
    @MainActor
    func cameraAllowed() async -> Bool {
        true
    }

    @MainActor
    func screen(
        _: FaceSession, language _: String, onEnd: @escaping @MainActor (FaceCheckEnd) -> Void
    ) -> AnyView {
        AnyView(VStack(spacing: CGFloat.five.space16) {
            FiveButton("Sample face check") { onEnd(.finished) }
                .accessibilityIdentifier("sample-face-finish")
            FiveButton("Stop", role: .secondary) { onEnd(.cancelled) }
                .accessibilityIdentifier("sample-face-cancel")
        }
        .padding(CGFloat.five.screenMargin))
    }
}

private struct PreviewScanner: CodeScanning {
    @MainActor
    func screen(language _: String, onEnd: @escaping @MainActor (CodeScanEnd) -> Void) -> AnyView {
        AnyView(VStack(spacing: CGFloat.five.space16) {
            FiveButton("Sample office code") { onEnd(.read(String(repeating: "a", count: 43))) }
                .accessibilityIdentifier("sample-code-read")
            FiveButton("Stop", role: .secondary) { onEnd(.cancelled) }
        }
        .padding(CGFloat.five.screenMargin))
    }
}
#endif
