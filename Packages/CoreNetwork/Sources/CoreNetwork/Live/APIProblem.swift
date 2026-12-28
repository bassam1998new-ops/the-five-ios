import CoreAuth
import Foundation
import HTTPTypes
import OpenAPIRuntime

/// One closed set of reasons a request did not succeed. Branch on `kind`; show `message`.
public struct APIProblem: Error, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// The session ended or belongs to another account now.
        case signedOut
        case denied
        case notFound
        case invalid
        case conflict
        /// The same key was already used for different content.
        case keyReused
        case tooMany
        case updateRequired
        /// The server does not offer this yet.
        case notAvailable
        /// An earlier send of this same request is still running.
        case inProgress
        /// The server cannot say whether the change was saved.
        case outcomeUnknown
        /// No answer, or an answer that could not be read.
        case unreachable
        /// The server saved this change on an earlier send and no longer has the full answer. It is
        /// confirmed, with no receipt to show.
        case savedEarlier
    }

    public let kind: Kind
    /// The server's own sentence, already in the requested language. Nil when there was no answer.
    public let message: String?
    /// Request field name to sentence, for showing the problem next to its field.
    public let fields: [String: String]
    /// The server's stored answer to an earlier send with the same key.
    let isStoredAnswer: Bool

    public init(_ kind: Kind, message: String? = nil, fields: [String: String] = [:]) {
        self.init(kind, message: message, fields: fields, isStoredAnswer: false)
    }

    private init(_ kind: Kind, message: String?, fields: [String: String], isStoredAnswer: Bool) {
        self.isStoredAnswer = isStoredAnswer
        self.kind = kind
        self.message = message
        self.fields = fields
    }

    /// True when a write may have been saved. The same request must be checked before a new one.
    public var leavesWriteUnconfirmed: Bool {
        switch kind {
        case .inProgress, .outcomeUnknown, .unreachable: true
        default: false
        }
    }

    /// Refused before the server looked at the key, so an earlier send may still have been saved.
    var saysNothingAboutEarlierSend: Bool {
        guard !isStoredAnswer else { return false }
        return switch kind {
        case .tooMany, .signedOut, .denied, .updateRequired, .notAvailable: true
        default: false
        }
    }
}

extension APIProblem {
    /// Never forwards an unknown error's text: it can hold request content or credentials.
    init(_ error: any Error) {
        if let problem = error as? APIProblem {
            self = problem
            return
        }
        if let client = error as? ClientError {
            // Only the server's own mark makes an answer that cannot be read a saved change.
            let isStoredSuccess = client.response.map { $0.status.kind == .successful && Self.isStored($0) } == true
            if isStoredSuccess, client.underlyingError is DecodingError {
                self.init(.savedEarlier)
            } else {
                self.init(client.underlyingError)
            }
            return
        }
        switch error as? SessionError {
        case .signedOut, .staleSession, .needsMFA, .needsTerms: self.init(.signedOut)
        case .forbidden: self.init(.denied)
        case .rateLimited: self.init(.tooMany)
        default: self.init(.unreachable)
        }
    }

    static let replayedHeader = "Idempotency-Replayed"

    static func isStored(_ response: HTTPResponse) -> Bool {
        HTTPField.Name(replayedHeader).flatMap { response.headerFields[$0] } == "true"
    }

    init(status: Int, envelope: Components.Schemas.ErrorEnvelope?, isStoredAnswer: Bool = false) {
        let code = envelope?.error.code
        let kind: Kind = switch (status, code) {
        case (_, "outcome_unknown"): .outcomeUnknown
        case (_, "request_in_progress"): .inProgress
        case (_, "idempotency_conflict"): .keyReused
        case (_, "not_available"), (501, _): .notAvailable
        case (401, _): .signedOut
        case (403, _): .denied
        case (404, _): .notFound
        case (400, _), (422, _): .invalid
        case (409, _): .conflict
        case (426, _): .updateRequired
        case (429, _): .tooMany
        default: .unreachable
        }
        self.init(
            kind,
            message: envelope.flatMap { Self.safe($0.error.message) },
            fields: (envelope?.error.fieldErrors?.additionalProperties ?? [:]).compactMapValues(Self.safe),
            isStoredAnswer: isStoredAnswer
        )
    }

    private static func safe(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.count > 600 ? nil : trimmed
    }
}
