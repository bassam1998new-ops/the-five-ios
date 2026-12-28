#if os(iOS)
import AVFoundation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
#else
import SwiftUI
#endif

/// The system camera and Photos picker. Neither needs access to the whole photo library.
enum ProofSources {
    @MainActor static var hasCamera: Bool {
        #if os(iOS)
        UIImagePickerController.isSourceTypeAvailable(.camera)
        #else
        false
        #endif
    }

    static var hasPhotos: Bool {
        #if os(iOS)
        true
        #else
        false
        #endif
    }

    /// Asks when the person has not answered yet. A recording without the microphone has no sound.
    static func cameraAllowed(video: Bool) async -> Bool {
        #if os(iOS)
        guard await AVCaptureDevice.requestAccess(for: .video) else { return false }
        if video {
            _ = await AVCaptureDevice.requestAccess(for: .audio)
        }
        return true
        #else
        false
        #endif
    }
}

extension View {
    /// Presents the camera or the Photos picker. The file handed back is a copy that is removed after `picked`.
    func proofSources(
        camera: Binding<Bool>, photos: Binding<Bool>, video: Bool, picked: @escaping @MainActor (URL) async -> Void
    ) -> some View {
        #if os(iOS)
        modifier(ProofSourcePickers(showsCamera: camera, showsPhotos: photos, video: video, picked: picked))
        #else
        self
        #endif
    }
}

#if os(iOS)
private struct ProofSourcePickers: ViewModifier {
    @Binding var showsCamera: Bool
    @Binding var showsPhotos: Bool
    let video: Bool
    let picked: @MainActor (URL) async -> Void
    @State private var item: PhotosPickerItem?

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $showsPhotos, selection: $item, matching: video ? .videos : .images)
            .onChange(of: item) {
                guard let chosen = item else { return }
                item = nil
                Task {
                    // A choice that cannot be loaded hands on a missing file, which is then reported as unreadable.
                    let file = try? await chosen.loadTransferable(type: PickedProof.self)
                    await hand(file?.url ?? temporaryProof("missing"))
                }
            }
            .fullScreenCover(isPresented: $showsCamera) {
                ProofCamera(video: video) { url in
                    showsCamera = false
                    if let url {
                        Task { await hand(url) }
                    }
                }
                .ignoresSafeArea()
            }
    }

    private func hand(_ url: URL) async {
        await picked(url)
        try? FileManager.default.removeItem(at: url)
    }
}

private func temporaryProof(_ pathExtension: String) -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        .appendingPathExtension(pathExtension)
}

private struct PickedProof: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .image) { proof in
            SentTransferredFile(proof.url)
        } importing: { received in
            try PickedProof(copying: received.file)
        }
        FileRepresentation(contentType: .movie) { proof in
            SentTransferredFile(proof.url)
        } importing: { received in
            try PickedProof(copying: received.file)
        }
    }

    init(copying file: URL) throws {
        url = temporaryProof(file.pathExtension)
        try FileManager.default.copyItem(at: file, to: url)
    }
}

private struct ProofCamera: UIViewControllerRepresentable {
    let video: Bool
    let onEnd: @MainActor (URL?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onEnd: onEnd)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = [(video ? UTType.movie : UTType.image).identifier]
        if video {
            picker.cameraCaptureMode = .video
            picker.videoMaximumDuration = ProofLimits.videoSeconds.upperBound
            picker.videoQuality = .typeMedium
        }
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_: UIImagePickerController, context _: Context) {}

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let onEnd: @MainActor (URL?) -> Void

        init(onEnd: @escaping @MainActor (URL?) -> Void) {
            self.onEnd = onEnd
        }

        func imagePickerController(
            _: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            // The system's own file can go away with the camera, so a copy is handed on.
            if let recorded = info[.mediaURL] as? URL {
                let copy = temporaryProof(recorded.pathExtension)
                try? FileManager.default.copyItem(at: recorded, to: copy)
                onEnd(copy)
            } else if let data = (info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 1) {
                let copy = temporaryProof("jpg")
                try? data.write(to: copy, options: .atomic)
                onEnd(copy)
            } else {
                onEnd(nil)
            }
        }

        func imagePickerControllerDidCancel(_: UIImagePickerController) {
            onEnd(nil)
        }
    }
}
#endif
