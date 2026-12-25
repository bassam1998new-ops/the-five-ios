import CoreNetwork
import Foundation
import SwiftUI
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

/// A file the person chose, read into memory only when the app would send it.
enum PickedFile {
    enum Rejection: Error, Equatable {
        case invalidType, unreadable, tooLarge

        /// The key of the words about it in the documents catalog.
        var copyKey: String {
            switch self {
            case .invalidType: "upload.invalidType"
            case .unreadable: "upload.unreadable"
            case .tooLarge: "upload.tooLarge"
            }
        }
    }

    static func contentType(forName name: String) -> String? {
        switch (name as NSString).pathExtension.lowercased() {
        case "pdf": "application/pdf"
        case "jpg", "jpeg": "image/jpeg"
        case "png": "image/png"
        case "webp": "image/webp"
        default: nil
        }
    }

    static func read(_ url: URL, limit: Int) -> Result<DocumentFile, Rejection> {
        #if canImport(Darwin)
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        #endif
        let name = url.lastPathComponent
        guard let type = contentType(forName: name) else { return .failure(.invalidType) }
        // The size is checked before the bytes are read into memory.
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 0 else {
            return .failure(.unreadable)
        }
        guard size <= limit else { return .failure(.tooLarge) }
        guard let data = try? Data(contentsOf: url), !data.isEmpty, data.count <= limit else {
            return .failure(.unreadable)
        }
        return .success(DocumentFile(name: String(name.suffix(200)), contentType: type, data: data))
    }
}

extension View {
    /// The system's file chooser, offering only the kinds of file the server takes.
    func filePicker(isPresented: Binding<Bool>, chosen: @escaping (URL) -> Void) -> some View {
        fileImporter(isPresented: isPresented, allowedContentTypes: [.pdf, .jpeg, .png, .webP]) { result in
            if case let .success(url) = result {
                chosen(url)
            }
        }
    }
}
