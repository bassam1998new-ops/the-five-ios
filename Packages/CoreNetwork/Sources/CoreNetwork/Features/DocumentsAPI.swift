import CoreAuth
import Foundation
import HTTPTypes
import OpenAPIRuntime

public enum DocumentKind: Sendable, Equatable, Hashable {
    case contract, nationalID, passport, visa, workPermit, certificate, other
    case unknown(String)

    public static let known: [DocumentKind] = [
        .contract,
        .nationalID,
        .passport,
        .visa,
        .workPermit,
        .certificate,
        .other,
    ]

    init(_ text: String) {
        self = Self.known.first { $0.wireValue == text } ?? .unknown(text)
    }

    public var wireValue: String {
        switch self {
        case .contract: "contract"
        case .nationalID: "national_id"
        case .passport: "passport"
        case .visa: "visa"
        case .workPermit: "work_permit"
        case .certificate: "certificate"
        case .other: "other"
        case let .unknown(text): text
        }
    }
}

public struct EmployeeDocument: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let employeeID: UUID
    public let title: String
    public let kind: DocumentKind
    public let issuedDay: String?
    public let expiryDay: String?
}

public struct DocumentLink: Sendable, Equatable {
    public let url: URL
    public let filename: String
}

public struct DocumentFile: Sendable, Equatable {
    public let name: String
    public let contentType: String
    public let data: Data

    public init(name: String, contentType: String, data: Data) {
        self.name = name
        self.contentType = contentType
        self.data = data
    }
}

public struct DocumentRegistration: Sendable, Equatable {
    public let employeeID: UUID
    public let title: String
    public let kind: DocumentKind
    public let storagePath: String
    public let contentType: String
    public let byteSize: Int
    /// The day the document stops being valid, `yyyy-MM-dd`.
    public let expiryDay: String?

    public init(
        employeeID: UUID, title: String, kind: DocumentKind, storagePath: String, contentType: String, byteSize: Int,
        expiryDay: String? = nil
    ) {
        self.employeeID = employeeID
        self.title = title
        self.kind = kind
        self.storagePath = storagePath
        self.contentType = contentType
        self.byteSize = byteSize
        self.expiryDay = expiryDay
    }
}

public extension LiveAPI {
    /// `employeeID` narrows the list to one person. Someone with a wide reach gets everyone without it.
    func documents(_ scope: SessionScope, employeeID: UUID?) async -> Result<[EmployeeDocument], APIProblem> {
        await read(scope) { client in
            let data = try await client.listDocuments(
                query: .init(employeeId: employeeID?.uuidString.lowercased())
            ).ok.body.json.data
            let items = try data.items.map { item in
                try EmployeeDocument(
                    id: AttendanceWire.id(item.id), employeeID: AttendanceWire.id(item.employeeId),
                    title: item.title, kind: DocumentKind(item.category),
                    issuedDay: DocumentsWire.day(item.issuedAt), expiryDay: DocumentsWire.day(item.expiresAt)
                )
            }
            // A page about one person never shows another's record, whatever came back.
            guard employeeID == nil || items.allSatisfy({ $0.employeeID == employeeID }) else {
                throw APIProblem(.unreachable)
            }
            return items
        }
    }

    /// Names for the people on the documents list. The list itself carries only record ids.
    func documentOwnerNames(_ scope: SessionScope) async -> Result<[UUID: String], APIProblem> {
        await read(scope) { client in
            var names: [UUID: String] = [:]
            for page in 0 ..< 50 {
                let data = try await client.listPeople(
                    query: .init(status: .all, limit: 100, offset: page * 100)
                ).ok.body.json.data
                for person in data.items {
                    try names[AttendanceWire.id(person.id)] = person.name
                }
                if data.items.isEmpty || (page + 1) * 100 >= data.total {
                    break
                }
            }
            return names
        }
    }

    func documentLink(_ scope: SessionScope, id: UUID) async -> Result<DocumentLink, APIProblem> {
        await read(scope) { client in
            let data = try await client.downloadDocument(path: .init(id: id.uuidString.lowercased()))
                .ok.body.json.data
            guard let url = URL(string: data.signedUrl) else { throw APIProblem(.unreachable) }
            return DocumentLink(url: url, filename: data.filename)
        }
    }

    /// The file behind a short-lived link. No account token goes to the storage host.
    func documentData(_ scope: SessionScope, _ link: DocumentLink) async -> Result<Data, APIProblem> {
        await read(scope) { _ in
            let data = try await storage(.get, link.url, body: nil, contentType: nil)
            guard !data.isEmpty else { throw APIProblem(.unreachable) }
            return data
        }
    }

    /// Puts the bytes in storage and returns where they are. Nothing is on the record until it is registered.
    /// Who manages documents names the person the file is for; adding to one's own record names nobody.
    func uploadDocumentFile(
        _ scope: SessionScope, _ file: DocumentFile, managedFor person: UUID?
    ) async -> Result<String, APIProblem> {
        await upload(scope, file, purpose: .document, employeeID: person)
    }

    func registerDocument(
        _ scope: SessionScope, key: UUID, _ document: DocumentRegistration
    ) async -> Result<UUID, APIProblem> {
        await write(scope, key: key) { client, header in
            guard let type = Components.Schemas.CreateDocumentRequest.contentTypePayload(
                rawValue: document.contentType
            ) else { throw APIProblem(.invalid) }
            let data = try await client.registerDocument(
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(
                    employeeId: document.employeeID.uuidString.lowercased(), title: document.title,
                    category: document.kind.wireValue, storagePath: document.storagePath,
                    contentType: type, byteSize: document.byteSize, expiresAt: document.expiryDay
                ))
            ).ok.body.json.data
            guard try AttendanceWire.id(data.employeeId) == document.employeeID,
                  data.title == document.title, data.category == document.kind.wireValue
            else { throw APIProblem(.unreachable) }
            return try AttendanceWire.id(data.id)
        }
    }
}

enum DocumentsWire {
    /// A document date is a calendar day. A real instant is read as its day at the workplace.
    static func day(_ text: String?) throws -> String? {
        guard let text else { return nil }
        if ServerDate.isDay(text) {
            return text
        }
        return try WorkplaceTime.day(of: AttendanceWire.instant(text))
    }
}

extension LiveAPI {
    static var fileLimit: Int {
        20 * 1024 * 1024
    }

    /// Asks for an upload address for this purpose and puts the file there.
    func upload(
        _ scope: SessionScope, _ file: DocumentFile,
        purpose: Components.Schemas.UploadSignRequest.purposePayload, requestKey: UUID? = nil, employeeID: UUID? = nil
    ) async -> Result<String, APIProblem> {
        await writeOnce(scope) { client, key in
            let data = try await client.signUpload(headers: .init(Idempotency_hyphen_Key: key), body: .json(.init(
                purpose: purpose, filename: file.name, contentType: file.contentType, byteSize: file.data.count,
                requestKey: requestKey?.uuidString.lowercased(), employeeId: employeeID?.uuidString.lowercased()
            ))).ok.body.json.data
            guard let url = URL(string: data.uploadUrl), file.data.count <= data.maxBytes else {
                throw APIProblem(.unreachable)
            }
            _ = try await storage(.put, url, body: file.data, contentType: file.contentType)
            return data.storagePath
        }
    }

    /// Reads or writes the bytes behind a signed address. No account token goes to the storage host.
    func storage(
        _ method: HTTPRequest.Method, _ url: URL, body: Data?, contentType: String?
    ) async throws -> Data {
        let (response, content) = try await storageResponse(method, url, body: body, contentType: contentType)
        guard response.status.kind == .successful else { throw APIProblem(.unreachable) }
        guard let content else { return Data() }
        return try await Data(collecting: content, upTo: Self.fileLimit)
    }

    func storageResponse(
        _ method: HTTPRequest.Method, _ url: URL, body: Data?, contentType: String?
    ) async throws -> (HTTPResponse, HTTPBody?) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: true), parts.scheme == "https",
              parts.host?.isEmpty == false
        else { throw APIProblem(.unreachable) }
        var origin = URLComponents()
        origin.scheme = parts.scheme
        origin.host = parts.host
        origin.port = parts.port
        guard let base = origin.url else { throw APIProblem(.unreachable) }
        let query = parts.percentEncodedQuery.map { "?" + $0 } ?? ""
        var request = HTTPRequest(
            method: method, scheme: nil, authority: nil, path: parts.percentEncodedPath + query
        )
        request.headerFields[.contentType] = contentType
        return try await transport.send(
            request, body: body.map { HTTPBody($0) }, baseURL: base, operationID: "storage"
        )
    }
}
