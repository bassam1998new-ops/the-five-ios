import CoreAuth
import Foundation
import OpenAPIRuntime

/// One photo or video an employee sent for a waiting correction.
public struct CorrectionProofFile: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable {
        case image
        case video
    }

    public let id: UUID
    public let kind: Kind
    public let sentAt: Date
}

public extension LiveAPI {
    /// The files whoever may decide the correction can open.
    func correctionProof(_ scope: SessionScope, correction: UUID) async -> Result<[CorrectionProofFile], APIProblem> {
        await read(scope) { client in
            let data = try await client.getAttendanceCorrectionsIdEvidence(
                path: .init(id: correction.uuidString.lowercased())
            ).ok.body.json.data
            return try data.items.map { item in
                guard let kind = CorrectionProofFile.Kind(rawValue: item.kind.rawValue) else {
                    throw APIProblem(.unreachable)
                }
                return try CorrectionProofFile(
                    id: AttendanceWire.id(item.id), kind: kind, sentAt: AttendanceWire.instant(item.createdAt)
                )
            }
        }
    }

    /// The bytes of one file. They are private: nothing on the way keeps a copy.
    func correctionProofData(
        _ scope: SessionScope, correction: UUID, file: UUID
    ) async -> Result<Data, APIProblem> {
        await read(scope) { client in
            let body = try await client.getAttendanceCorrectionsIdEvidenceEvidenceId(
                path: .init(id: correction.uuidString.lowercased(), evidenceId: file.uuidString.lowercased())
            ).ok.body.binary
            return try await Data(collecting: body, upTo: EvidenceRequest.fileLimit)
        }
    }
}
