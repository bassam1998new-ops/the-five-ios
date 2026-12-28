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

    /// The kinds of file an upload may offer, by name ending.
    enum Accepted {
        /// What anyone may send.
        case basic
        /// What who manages documents may put on a record as well.
        case register

        var types: [String: String] {
            let basic = [
                "pdf": "application/pdf", "jpg": "image/jpeg", "jpeg": "image/jpeg", "png": "image/png",
                "webp": "image/webp",
            ]
            guard self == .register else { return basic }
            let office = "application/vnd.openxmlformats-officedocument"
            return basic.merging([
                "gif": "image/gif", "heic": "image/heic", "heif": "image/heif", "doc": "application/msword",
                "docx": "\(office).wordprocessingml.document", "xls": "application/vnd.ms-excel",
                "xlsx": "\(office).spreadsheetml.sheet",
            ]) { first, _ in first }
        }
    }

    static func read(_ url: URL, limit: Int, accepted: Accepted = .basic) -> Result<DocumentFile, Rejection> {
        #if canImport(Darwin)
        let scoped = url.startAccessingSecurityScopedResource()
        defer {
            if scoped {
                url.stopAccessingSecurityScopedResource()
            }
        }
        #endif
        let name = url.lastPathComponent
        guard let type = accepted.types[url.pathExtension.lowercased()] else { return .failure(.invalidType) }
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

private extension PickedFile.Accepted {
    var contentTypes: [UTType] {
        #if canImport(UniformTypeIdentifiers)
        types.keys.sorted().compactMap { UTType(filenameExtension: $0) }
        #else
        [.pdf, .jpeg, .png, .webP]
        #endif
    }
}

extension View {
    /// The system's file chooser, offering only the kinds of file the server takes.
    func filePicker(
        isPresented: Binding<Bool>, accepted: PickedFile.Accepted = .basic, chosen: @escaping (URL) -> Void
    ) -> some View {
        fileImporter(isPresented: isPresented, allowedContentTypes: accepted.contentTypes) { result in
            if case let .success(url) = result {
                chosen(url)
            }
        }
    }
}
