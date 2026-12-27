import CoreAuth
import Foundation
import HTTPTypes
import OpenAPIRuntime

public extension LiveAPI {
    /// Re-sign once only if the storage service explicitly rejected the short-lived signed token.
    /// The authenticated document endpoint still decides whether the same record can be read.
    func downloadedDocument(_ scope: SessionScope, id: UUID) async -> Result<DocumentFile, APIProblem> {
        await read(scope) { client in
            do {
                return try await downloadDocument(scope, id: id, client: client)
            } catch SignedDocumentLinkRejection.expired {
                guard await documentScopeIsCurrent(scope) else { throw APIProblem(.signedOut) }
                // The same generated document call, same record, and current scope; never reuse a rejected URL.
                return try await downloadDocument(scope, id: id, client: client)
            }
        }
    }

    /// A request proof is a separate signed link. Admit only its known PDF/image types, never the
    /// filename alone, and do not send the caller's bearer to storage.
    func reviewedRequestProof(_ scope: SessionScope, _ link: DocumentLink) async -> Result<DocumentFile, APIProblem> {
        await read(scope) { _ in
            guard let parts = URLComponents(url: link.url, resolvingAgainstBaseURL: false),
                  parts.scheme == "https", parts.host?.isEmpty == false,
                  parts.user == nil, parts.password == nil, parts.fragment == nil
            else { throw APIProblem(.unreachable) }
            let (response, body) = try await storageResponse(.get, link.url, body: nil, contentType: nil)
            guard response.status.code == 200, let body,
                  let type = response.headerFields[.contentType]?.split(separator: ";", maxSplits: 1).first?
                      .trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                  ["application/pdf", "image/jpeg", "image/png", "image/webp"].contains(type),
                  let ext = DocumentDownloadType.fileExtension(type)
            else { throw APIProblem(.unreachable) }
            let bytes = try await Data(collecting: body, upTo: 5 * 1024 * 1024)
            guard !bytes.isEmpty, response.headerFields[.contentLength].map({ Int($0) == bytes.count }) ?? true,
                  DocumentDownloadType.matches(bytes, contentType: type)
            else {
                throw APIProblem(.unreachable)
            }
            let stem = (link.filename as NSString).deletingPathExtension
            return DocumentFile(name: "\(stem).\(ext)", contentType: type, data: bytes)
        }
    }

    func documentScopeIsCurrent(_ scope: SessionScope) async -> Bool {
        await authorization.owns(scope) && !Task.isCancelled
    }
}

private extension LiveAPI {
    func downloadDocument(_ scope: SessionScope, id: UUID, client: Client) async throws -> DocumentFile {
        guard await documentScopeIsCurrent(scope) else { throw APIProblem(.signedOut) }
        let link = try await client.downloadDocument(path: .init(id: id.uuidString.lowercased())).ok.body.json.data
        guard link.expiresInSeconds > 0, !link.filename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let url = URL(string: link.signedUrl), let parts = URLComponents(
                  url: url,
                  resolvingAgainstBaseURL: false
              ),
              parts.scheme == "https", parts.host?.isEmpty == false,
              parts.user == nil, parts.password == nil, parts.fragment == nil
        else { throw APIProblem(.unreachable) }
        guard await documentScopeIsCurrent(scope) else { throw APIProblem(.signedOut) }

        let (response, body) = try await storageResponse(.get, url, body: nil, contentType: nil)
        guard await documentScopeIsCurrent(scope) else { throw APIProblem(.signedOut) }
        if [400, 401].contains(response.status.code), await SignedDocumentLinkRejection.isExpired(body) {
            throw SignedDocumentLinkRejection.expired
        }
        guard response.status.code == 200, let body,
              let contentType = response.headerFields[.contentType]?.split(separator: ";", maxSplits: 1).first?
                  .trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              let type = Components.Schemas.CreateDocumentRequest.contentTypePayload(rawValue: contentType),
              let ext = DocumentDownloadType.fileExtension(contentType)
        else { throw APIProblem(.unreachable) }
        let length: Int?
        if let header = response.headerFields[.contentLength] {
            guard let count = Int(header), (1 ... Self.fileLimit).contains(count) else {
                throw APIProblem(.unreachable)
            }
            length = count
        } else {
            length = nil
        }
        let data = try await Data(collecting: body, upTo: Self.fileLimit)
        guard !data.isEmpty, length == nil || length == data.count,
              DocumentDownloadType.matches(data, contentType: type.rawValue)
        else { throw APIProblem(.unreachable) }

        // The trusted content type sets the extension, not an arbitrary label from the link.
        let stem = (link.filename as NSString).deletingPathExtension
        return DocumentFile(name: "\(stem).\(ext)", contentType: type.rawValue, data: data)
    }
}

/// Both storage error envelopes have a machine-readable invalid/expired token code. Do not infer expiration
/// from a status alone, a human message, access denial, or an unrecognized response.
private enum SignedDocumentLinkRejection: Error {
    case expired

    private struct StorageError: Decodable {
        let code: String?
        let error: String?
    }

    static func isExpired(_ body: HTTPBody?) async -> Bool {
        guard let body,
              let data = try? await Data(collecting: body, upTo: 4096),
              let rejection = try? JSONDecoder().decode(StorageError.self, from: data),
              let code = rejection.code ?? rejection.error
        else { return false }
        return ["InvalidJWT", "ExpiredToken"].contains(code) && rejection.error != "AccessDenied"
    }
}

enum DocumentDownloadType {
    static func fileExtension(_ contentType: String) -> String? {
        switch contentType {
        case "application/pdf": "pdf"
        case "image/jpeg": "jpg"
        case "image/png": "png"
        case "image/webp": "webp"
        case "image/gif": "gif"
        case "image/heic": "heic"
        case "image/heif": "heif"
        case "application/msword": "doc"
        case "application/vnd.openxmlformats-officedocument.wordprocessingml.document": "docx"
        case "application/vnd.ms-excel": "xls"
        case "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet": "xlsx"
        default: nil
        }
    }

    /// A small file-signature check before Quick Look. This is not a full parser and does not decompress files.
    static func matches(_ data: Data, contentType: String) -> Bool {
        let head = Array(data.prefix(12))
        switch fileExtension(contentType) {
        case "pdf": return head.starts(with: "%PDF-".utf8)
        case "jpg": return head.starts(with: [0xFF, 0xD8, 0xFF])
        case "png": return head.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        case "gif": return head.starts(with: "GIF87a".utf8) || head.starts(with: "GIF89a".utf8)
        case "webp":
            return head.starts(with: "RIFF".utf8) && head.dropFirst(8).starts(with: "WEBP".utf8)
        case "heic", "heif":
            let brands = ["heic", "heix", "hevc", "hevx", "heim", "heis", "hevm", "hevs", "mif1", "msf1"]
            return head.dropFirst(4).starts(with: "ftyp".utf8)
                && brands.contains { head.dropFirst(8).elementsEqual($0.utf8) }
        case "doc", "xls":
            return head.starts(with: [0xD0, 0xCF, 0x11, 0xE0, 0xA1, 0xB1, 0x1A, 0xE1])
        case "docx", "xlsx": return head.starts(with: [0x50, 0x4B, 0x03, 0x04])
        default: return false
        }
    }
}
