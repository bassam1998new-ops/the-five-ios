import Foundation
import SwiftUI
import UniformTypeIdentifiers
#if os(iOS)
import AVFoundation
import PhotosUI
import UIKit
#endif

/// The system camera, selected-only Photos and Files pickers.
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
        if video { _ = await AVCaptureDevice.requestAccess(for: .audio) }
        return true
        #else
        false
        #endif
    }

    static func copy(
        _ url: URL, for ticket: ProofSelection, securityScoped: Bool = false
    ) -> Result<SelectedProofInput, ProofFault> {
        do {
            return try .success(PrivateProofCopies.owner.copy(url, for: ticket.files, securityScoped: securityScoped))
        } catch {
            return .failure(.unreadable)
        }
    }
}

/// The importer lives in a view whose identity is the exact original ticket. Its callbacks never
/// dereference a replacement selection; the security-scoped URL belongs to the Files provider.
struct ProofFileImporter: View {
    let ticket: ProofSelection
    let model: CorrectionProofModel
    let dismiss: @MainActor () -> Void
    @State private var isImporting = false

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .fileImporter(
                isPresented: $isImporting, allowedContentTypes: [ticket.kind == .video ? .movie : .image],
                allowsMultipleSelection: false,
                onCompletion: selected,
                onCancellation: cancelled
            )
            .task {
                if model.mayPresent(ticket) { isImporting = true }
            }
            .onDisappear { model.presentationEnded(ticket) }
    }

    private func cancelled() {
        model.presentationEnded(ticket)
        dismiss()
    }

    private func selected(_ result: Result<[URL], Error>) {
        guard model.claim(ticket) else { dismiss(); return }
        dismiss()
        // The original Files URL is read through its selected security scope only, never removed.
        let original = ticket
        let receiver = model
        Task {
            let input: Result<SelectedProofInput, ProofFault> = if let url = selectedURL(result) {
                await Task.detached {
                    ProofSources.copy(url, for: original, securityScoped: true)
                }.value
            } else {
                .failure(.unreadable)
            }
            await receiver.choose(input, for: original)
        }
    }

    private func selectedURL(_ result: Result<[URL], Error>) -> URL? {
        guard case let .success(urls) = result, urls.count == 1 else { return nil }
        return urls.first
    }
}

#if os(iOS)
/// The coordinator retains one immutable presentation. Photos receives one selected item through
/// PHPicker without PHPhotoLibrary access or a global Transferable that could pick a new generation.
struct NativeProofPicker: UIViewControllerRepresentable {
    let ticket: ProofSelection
    let model: CorrectionProofModel
    let dismiss: @MainActor () -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(ticket: ticket, model: model, dismiss: dismiss)
    }

    func makeUIViewController(context: Context) -> UIViewController {
        if ticket.source == .camera {
            let picker = UIImagePickerController()
            picker.sourceType = .camera
            picker.mediaTypes = [(ticket.kind == .video ? UTType.movie : UTType.image).identifier]
            if ticket.kind == .video {
                picker.cameraCaptureMode = .video
                picker.videoMaximumDuration = ProofLimits.videoSeconds.upperBound
                picker.videoQuality = .typeMedium
            }
            picker.delegate = context.coordinator
            return picker
        }
        var configuration = PHPickerConfiguration()
        configuration.selectionLimit = 1
        configuration.filter = ticket.kind == .video ? .videos : .images
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_: UIViewController, context _: Context) {}

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let ticket: ProofSelection
        private let model: CorrectionProofModel
        private let dismiss: @MainActor () -> Void

        init(ticket: ProofSelection, model: CorrectionProofModel, dismiss: @escaping @MainActor () -> Void) {
            self.ticket = ticket
            self.model = model
            self.dismiss = dismiss
        }

        private func cancel() {
            model.presentationEnded(ticket)
            dismiss()
        }

        func picker(_: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            guard ticket.source == .photos, results.count == 1, let provider = results.first?.itemProvider else {
                cancel()
                return
            }
            guard model.claim(ticket) else { dismiss(); return }
            let selected = ticket
            let receiver = model
            let type = (selected.kind == .video ? UTType.movie : UTType.image).identifier
            dismiss()
            guard provider.hasItemConformingToTypeIdentifier(type) else {
                Task { await receiver.choose(.failure(.unreadable), for: selected) }
                return
            }
            provider.loadFileRepresentation(forTypeIdentifier: type) { file, _ in
                // The provider's file expires after this callback returns. The old reservation is
                // checked before copying, even if the transfer completes after sign-out.
                let result = file.map { ProofSources.copy($0, for: selected) } ?? .failure(.unreadable)
                Task { @MainActor in await receiver.choose(result, for: selected) }
            }
        }

        func imagePickerController(
            _: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            guard ticket.source == .camera, model.claim(ticket) else { dismiss(); return }
            let input = cameraInput(info)
            dismiss()
            Task { await model.choose(input, for: ticket) }
        }

        private func cameraInput(
            _ info: [UIImagePickerController.InfoKey: Any]
        ) -> Result<SelectedProofInput, ProofFault> {
            if ticket.kind == .video {
                guard let recorded = info[.mediaURL] as? URL else { return .failure(.unreadable) }
                // The borrowed camera movie may vanish on dismissal.
                return ProofSources.copy(recorded, for: ticket)
            }
            guard let image = info[.originalImage] as? UIImage else { return .failure(.unreadable) }
            return cameraPhoto(image)
        }

        private func cameraPhoto(_ image: UIImage) -> Result<SelectedProofInput, ProofFault> {
            guard let data = image.jpegData(compressionQuality: 1) else { return .failure(.unreadable) }
            do {
                return try .success(PrivateProofCopies.owner.store(data, extension: "jpg", for: ticket.files))
            } catch {
                return .failure(.unreadable)
            }
        }

        func imagePickerControllerDidCancel(_: UIImagePickerController) {
            cancel()
        }
    }
}

extension NativeProofPicker.Coordinator: PHPickerViewControllerDelegate {}
#endif
