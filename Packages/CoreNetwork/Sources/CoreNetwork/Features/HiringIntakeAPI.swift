import CoreAuth
import Foundation
import HTTPTypes

/// Values for a new candidate, not a replacement for the generated request.
public struct CandidateIntake: Equatable, Sendable {
    public var name: String
    public var title: String?
    public var company: String?
    public var experience: String?
    public var city: String?
    public var email: String?
    public var phone: String?
    public var source: String?
    public var roleID: UUID?
    public var distinct = false

    public init(name: String) {
        self.name = name
    }

    public var isValid: Bool {
        let optional = [title, company, experience, city, email, phone, source].compactMap(\.self)
        return (1 ... 200).contains(name.trimmingCharacters(in: .whitespacesAndNewlines).utf16.count)
            && optional.allSatisfy { $0.utf16.count <= 5000 }
            && (email.map { $0.contains("@") && !$0.contains(where: \.isWhitespace) } ?? true)
    }
}

public struct CandidateIntakeReceipt: Equatable, Sendable {
    public enum Application: String, Sendable {
        case saved, failed
        case notRequested = "not_requested"
    }

    public let candidateID: UUID
    public let application: Application
}

/// These flags come from the exact record-specific CV endpoint, never from the person's title.
public struct CandidateCVRights: Equatable, Sendable {
    public let canUpload: Bool
    public let canOpen: Bool

    public init(canUpload: Bool, canOpen: Bool) {
        self.canUpload = canUpload
        self.canOpen = canOpen
    }
}

/// The only two file types offered by the CV flow.
public enum CandidateCVKind: String, Equatable, Sendable {
    case pdf, docx

    public static let limit = 4 * 1024 * 1024

    public var contentType: String {
        switch self {
        case .pdf: "application/pdf"
        case .docx: "application/vnd.openxmlformats-officedocument.wordprocessingml.document"
        }
    }

    public init?(file: DocumentFile) {
        guard (1 ... Self.limit).contains(file.data.count),
              (1 ... 200).contains(file.name.utf16.count),
              let kind = Self(rawValue: (file.name as NSString).pathExtension.lowercased()),
              file.contentType == kind.contentType
        else { return nil }
        self = kind
    }
}

/// Holds a storage registration only in memory, for the exact candidate selected at upload.
public struct CandidateCVRegistration: Equatable, Sendable {
    public let candidateID: UUID
    public let storagePath: String

    public init(candidateID: UUID, storagePath: String) {
        self.candidateID = candidateID
        self.storagePath = storagePath
    }
}

public extension LiveAPI {
    func canAddHiringCandidate(_ scope: SessionScope) async -> Result<Bool, APIProblem> {
        await read(scope) { client in
            try await client.getHiringCandidateabilities().ok.body.json.data.canAdd
        }
    }

    /// A repeated key retrieves the original candidate ID, never creates a second record.
    func createCandidate(
        _ scope: SessionScope, key: UUID, _ draft: CandidateIntake
    ) async -> Result<CandidateIntakeReceipt, APIProblem> {
        guard draft.isValid else { return .failure(APIProblem(.invalid)) }
        let result = await write(scope, key: key) { client, header in
            let data = try await client.postHiringCandidates(
                headers: .init(Idempotency_hyphen_Key: header), body: .json(.init(
                    name: draft.name, title: draft.title, company: draft.company, experience: draft.experience,
                    city: draft.city, email: draft.email, phone: draft.phone, source: draft.source,
                    roleId: draft.roleID?.uuidString.lowercased(), distinct: draft.distinct
                ))
            ).created.body.json.data
            guard let application = CandidateIntakeReceipt.Application(rawValue: data.application.rawValue)
            else { throw APIProblem(.unreachable) }
            return try CandidateIntakeReceipt(candidateID: AttendanceWire.id(data.id), application: application)
        }
        guard await authorization.owns(scope), !Task.isCancelled else { return .failure(.init(.signedOut)) }
        return result
    }

    func candidateCVRights(
        _ scope: SessionScope, id: UUID
    ) async -> Result<CandidateCVRights, APIProblem> {
        await read(scope) { client in
            let data = try await client.getHiringCandidatesIdCv(path: .init(id: id.uuidString.lowercased()))
                .ok.body.json.data
            return CandidateCVRights(canUpload: data.canUpload, canOpen: data.canOpen)
        }
    }

    /// Each explicit open is recorded by the server. No account bearer token reaches storage,
    /// and the address is neither exposed to the UI nor retained for another opening.
    func candidateCVLink(_ scope: SessionScope, id: UUID) async -> Result<DocumentLink, APIProblem> {
        await read(scope) { client in
            let data = try await client.postHiringCandidatesIdCvOpen(path: .init(id: id.uuidString.lowercased()))
                .ok.body.json.data
            guard let url = URL(string: data.url), url.scheme == "https", url.host?.isEmpty == false,
                  url.user == nil, url.password == nil,
                  data.expiresInSeconds > 0, let kind = CandidateCVKind(rawValue: data.kind.rawValue)
            else { throw APIProblem(.unreachable) }
            return DocumentLink(url: url, filename: "CV." + kind.rawValue)
        }
    }

    /// Reads the signed CV address only while the same account still owns the scope.
    func candidateCVData(_ scope: SessionScope, _ link: DocumentLink) async -> Result<Data, APIProblem> {
        guard await authorization.owns(scope), !Task.isCancelled else { return .failure(.init(.signedOut)) }
        return await read(scope) { _ in
            let data = try await storage(.get, link.url, body: nil, contentType: nil)
            guard (1 ... CandidateCVKind.limit).contains(data.count) else { throw APIProblem(.unreachable) }
            return data
        }
    }

    /// Only an uploaded file for the selected candidate is returned. A signing failure is not
    /// a completed upload: an explicit retry obtains a fresh signed address, then registration
    /// itself has a separate stable key.
    func uploadCandidateCV(
        _ scope: SessionScope, id: UUID, _ file: DocumentFile
    ) async -> Result<CandidateCVRegistration, APIProblem> {
        guard let kind = CandidateCVKind(file: file) else { return .failure(APIProblem(.invalid)) }
        let result = await writeOnce(scope) { client, key in
            let data = try await client.signUpload(
                headers: .init(Idempotency_hyphen_Key: key), body: .json(.init(
                    purpose: .candidate_cv, filename: file.name, contentType: kind.contentType,
                    byteSize: file.data.count, candidateId: id.uuidString.lowercased()
                ))
            ).ok.body.json.data
            guard let url = URL(string: data.uploadUrl), url.scheme == "https", url.host?.isEmpty == false,
                  url.user == nil, url.password == nil,
                  data.method.rawValue == "PUT", data.expiresInSeconds > 0, file.data.count <= data.maxBytes,
                  (1 ... 300).contains(data.storagePath.utf16.count)
            else { throw APIProblem(.unreachable) }
            guard await authorization.owns(scope), !Task.isCancelled else { throw APIProblem(.signedOut) }
            _ = try await storage(.put, url, body: file.data, contentType: kind.contentType)
            return CandidateCVRegistration(candidateID: id, storagePath: data.storagePath)
        }
        guard await authorization.owns(scope), !Task.isCancelled else { return .failure(.init(.signedOut)) }
        return result
    }

    func attachCandidateCV(
        _ scope: SessionScope, key: UUID, _ registration: CandidateCVRegistration
    ) async -> Result<UUID, APIProblem> {
        guard (1 ... 300).contains(registration.storagePath.utf16.count) else {
            return .failure(APIProblem(.invalid))
        }
        let result = await write(scope, key: key) { client, header in
            let data = try await client.postHiringCandidatesIdCv(
                path: .init(id: registration.candidateID.uuidString.lowercased()),
                headers: .init(Idempotency_hyphen_Key: header),
                body: .json(.init(storagePath: registration.storagePath))
            ).ok.body.json.data
            let id = try AttendanceWire.id(data.id)
            guard id == registration.candidateID else { throw APIProblem(.unreachable) }
            return id
        }
        guard await authorization.owns(scope), !Task.isCancelled else { return .failure(.init(.signedOut)) }
        return result
    }
}
