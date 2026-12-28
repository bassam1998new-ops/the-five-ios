#if os(iOS)
import AVFoundation
import CoreContracts
import DesignSystem
import SwiftUI

/// Reads the office's QR code with the camera. Frames are never kept.
public struct PhoneCodeScanner: CodeScanning {
    public init() {}

    @MainActor
    public func screen(language: String, onEnd: @escaping @MainActor (CodeScanEnd) -> Void) -> AnyView {
        let copy = CheckinCopy(language: FiveAppLanguage(rawValue: language) ?? .english)
        return AnyView(ScannerScreen(copy: copy, onEnd: onEnd))
    }
}

private struct ScannerScreen: View {
    let copy: CheckinCopy
    let onEnd: @MainActor (CodeScanEnd) -> Void

    var body: some View {
        VStack(spacing: CGFloat.five.space16) {
            Text(copy("code.hint"))
                .font(Font.five.body)
                .foregroundStyle(Color.five.ink)
                .fixedSize(horizontal: false, vertical: true)
            CameraView(onEnd: onEnd)
                .accessibilityLabel(copy("code.hint"))
            FiveButton(copy("code.cancel"), role: .secondary) { onEnd(.cancelled) }
        }
        .padding(CGFloat.five.screenMargin)
    }
}

private struct CameraView: UIViewControllerRepresentable {
    let onEnd: @MainActor (CodeScanEnd) -> Void

    func makeUIViewController(context _: Context) -> CameraController {
        CameraController(onEnd: onEnd)
    }

    func updateUIViewController(_: CameraController, context _: Context) {}
}

/// The session is only started and stopped off the main thread, as AVFoundation asks.
private final class Camera: @unchecked Sendable {
    let session = AVCaptureSession()
}

private final class CameraController: UIViewController, @preconcurrency AVCaptureMetadataOutputObjectsDelegate {
    private let camera = Camera()
    private let onEnd: @MainActor (CodeScanEnd) -> Void
    private var preview: AVCaptureVideoPreviewLayer?
    private var isDone = false

    init(onEnd: @escaping @MainActor (CodeScanEnd) -> Void) {
        self.onEnd = onEnd
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        Task {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized: start()
            case .notDetermined:
                if await AVCaptureDevice.requestAccess(for: .video) {
                    start()
                } else {
                    finish(.cameraDenied)
                }
            default: finish(.cameraDenied)
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        stop()
    }

    private func start() {
        let session = camera.session
        let output = AVCaptureMetadataOutput()
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input), session.canAddOutput(output)
        else {
            finish(.unavailable)
            return
        }
        session.addInput(input)
        session.addOutput(output)
        output.setMetadataObjectsDelegate(self, queue: .main)
        output.metadataObjectTypes = [.qr]
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        layer.frame = view.bounds
        view.layer.addSublayer(layer)
        preview = layer
        Task.detached { [camera] in camera.session.startRunning() }
    }

    private func stop() {
        Task.detached { [camera] in camera.session.stopRunning() }
    }

    private func finish(_ end: CodeScanEnd) {
        guard !isDone else { return }
        isDone = true
        stop()
        onEnd(end)
    }

    func metadataOutput(
        _: AVCaptureMetadataOutput, didOutput objects: [AVMetadataObject], from _: AVCaptureConnection
    ) {
        if let text = (objects.first as? AVMetadataMachineReadableCodeObject)?.stringValue {
            finish(.read(text))
        }
    }
}
#endif
