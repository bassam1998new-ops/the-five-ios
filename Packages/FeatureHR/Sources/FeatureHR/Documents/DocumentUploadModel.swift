import CoreNetwork
import Foundation
import Observation

/// Uploads a file for one employee, the signed-in one unless another is named.
/// The bytes go to storage, then the record is registered.
@MainActor
@Observable
final class DocumentUploadModel {
    static let limit = 10 * 1024 * 1024
    /// The server takes less from a person adding to their own record.
    static let ownLimit = 5 * 1024 * 1024
    static let kinds: [DocumentKind] = [.nationalID, .passport, .visa, .certificate, .other]

    let context: HRFeatureContext
    /// Whose record the file is added to. Nil when there is nobody to add it to.
    let employeeID: UUID?
    let write: SafeWrite<DocumentRegistration, UUID>
    var title = ""
    var kind = DocumentKind.nationalID
    var hasExpiry = false
    var expiry = Date()
    private(set) var file: DocumentFile?
    /// A copy key for a file or name the app will not send.
    private(set) var rejection: String?
    private(set) var isUploading = false
    private(set) var uploadProblem: APIProblem?
    /// Where the chosen file already is, so trying again does not send it twice.
    private var storedPath: String?

    /// Another person's record needs the capability for it.
    init(context: HRFeatureContext, for person: UUID? = nil) {
        self.context = context
        let isOwn = person == nil || person == context.employeeID
        employeeID = isOwn ? context.employeeID : context.may(.uploadEmployeeDocuments) ? person : nil
        write = SafeWrite { [context] document, key in
            await context.api.registerDocument(context.scope, key: key, document)
        }
    }

    /// A contract is added by HR, not by the person it is with.
    var kinds: [DocumentKind] {
        employeeID == context.employeeID ? Self.kinds : DocumentKind.known
    }

    private var managesDocuments: Bool {
        context.may(.uploadEmployeeDocuments)
    }

    var sizeLimit: Int {
        managesDocuments ? Self.limit : Self.ownLimit
    }

    var accepted: PickedFile.Accepted {
        managesDocuments ? .register : .basic
    }

    /// The words that list the kinds of file this upload takes.
    var hintKey: String {
        managesDocuments ? "upload.hint.register" : "upload.hint"
    }

    var sizeLimitMegabytes: Int {
        sizeLimit / (1024 * 1024)
    }

    var isBusy: Bool {
        isUploading || write.isSending
    }

    func choose(_ url: URL) {
        file = nil
        storedPath = nil
        uploadProblem = nil
        write.clear()
        switch PickedFile.read(url, limit: sizeLimit, accepted: accepted) {
        case let .success(picked):
            rejection = nil
            file = picked
            if title.isEmpty {
                title = String((url.lastPathComponent as NSString).deletingPathExtension.prefix(200))
            }
        case let .failure(problem):
            rejection = problem == .invalidType && managesDocuments ? "upload.invalidType.register" : problem.copyKey
        }
    }

    /// True once the server has confirmed the record.
    func submit() async -> Bool {
        let name = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let file, let employeeID, !isBusy, write.unconfirmedDraft == nil else {
            return false
        }
        guard (1 ... 200).contains(name.count) else {
            rejection = "upload.invalidName"
            return false
        }
        rejection = nil
        uploadProblem = nil
        guard let path = await stored(file) else { return false }
        let document = DocumentRegistration(
            employeeID: employeeID, title: name, kind: kind, storagePath: path,
            contentType: file.contentType, byteSize: file.data.count,
            expiryDay: hasExpiry ? WorkplaceTime.day(of: expiry) : nil
        )
        await write.send(document)
        if write.isSaved {
            return true
        }
        note(write.problem)
        return false
    }

    private func stored(_ file: DocumentFile) async -> String? {
        if let storedPath {
            return storedPath
        }
        isUploading = true
        defer { isUploading = false }
        let person = managesDocuments ? employeeID : nil
        switch await context.api.uploadDocumentFile(context.scope, file, managedFor: person) {
        case let .success(path):
            storedPath = path
            return path
        case let .failure(problem):
            uploadProblem = problem
            note(problem)
            return nil
        }
    }

    private func note(_ problem: APIProblem?) {
        guard let problem, [.signedOut, .denied, .updateRequired].contains(problem.kind) else { return }
        context.report(problem)
    }
}
