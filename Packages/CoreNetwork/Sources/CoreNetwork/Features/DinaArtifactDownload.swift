import CoreAuth
import Foundation
import HTTPTypes
import OpenAPIRuntime

public extension DinaFile {
    /// The published attachment list is bounded. Preview only formats whose bytes we can recognize.
    var canPreview: Bool {
        isReady && (1 ... 20 * 1024 * 1024).contains(byteSize)
            && DinaAttachmentType.fileExtension(mimeType) != nil
    }
}

public extension LiveAPI {
    /// Exact metadata and bytes from the scoped attachment download, not a saved editable artifact.
    func downloadedDinaArtifact(_ scope: SessionScope, file: DinaFile) async -> Result<DocumentFile, APIProblem> {
        await read(scope) { client in
            guard file.canPreview, await authorization.owns(scope) else { throw APIProblem(.denied) }
            let response = try await client.downloadDinaArtifact(path: .init(id: DinaWire.text(file.id))).ok.body.json
            let data = response.data
            let mime = DinaAttachmentType.normalized(file.mimeType)
            guard response.ok, try DinaWire.same(data.id, file.id) == file.id, data.expiresInSeconds > 0,
                  data.name == file.name, DinaAttachmentType.normalized(data.mimeType) == mime,
                  let url = DinaWire.signedURL(data.downloadUrl), let ext = DinaAttachmentType.fileExtension(mime)
            else { throw APIProblem(.unreachable) }
            guard await authorization.owns(scope) else { throw APIProblem(.signedOut) }
            let (storage, body) = try await storageResponse(.get, url, body: nil, contentType: nil)
            guard await authorization.owns(scope), storage.status.code == 200, let body,
                  let content = storage.headerFields[.contentType], DinaAttachmentType.normalized(content) == mime,
                  storage.headerFields[.contentLength].map({ Int($0) == file.byteSize }) != false
            else { throw APIProblem(.unreachable) }
            let bytes = try await Data(collecting: body, upTo: file.byteSize)
            guard bytes.count == file.byteSize, DinaAttachmentType.matches(bytes, mime: mime),
                  await authorization.owns(scope) else { throw APIProblem(.unreachable) }
            let stem = (file.name as NSString).deletingPathExtension
            return DocumentFile(name: "\(stem).\(ext)", contentType: mime, data: bytes)
        }
    }
}

/// A conservative file-signature check, not a parser. Unknown formats remain listed but closed.
enum DinaAttachmentType {
    static func normalized(_ mime: String) -> String {
        mime.components(separatedBy: ";")[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func fileExtension(_ mime: String) -> String? {
        let mime = normalized(mime)
        if let ext = DocumentDownloadType.fileExtension(mime) { return ext }
        return switch mime {
        case "text/plain": "txt"
        case "text/csv": "csv"
        case "text/tab-separated-values": "tsv"
        case "audio/mpeg": "mp3"
        case "audio/wav", "audio/x-wav": "wav"
        case "audio/mp4", "audio/x-m4a": "m4a"
        case "video/mp4": "mp4"
        case "video/quicktime": "mov"
        default: nil
        }
    }

    static func matches(_ data: Data, mime: String) -> Bool {
        if DocumentDownloadType.fileExtension(mime) != nil {
            return DocumentDownloadType.matches(data, contentType: mime)
        }
        let head = Array(data.prefix(12))
        switch fileExtension(mime) {
        case "txt", "csv", "tsv":
            return !data.contains(0) && String(data: data, encoding: .utf8) != nil
        case "mp3":
            return head.starts(with: "ID3".utf8) || (head.count >= 2 && head[0] == 0xFF && head[1] & 0xE0 == 0xE0)
        case "wav":
            return head.starts(with: "RIFF".utf8) && head.dropFirst(8).starts(with: "WAVE".utf8)
        case "m4a", "mp4", "mov":
            return head.dropFirst(4).starts(with: "ftyp".utf8)
        default:
            return false
        }
    }
}
