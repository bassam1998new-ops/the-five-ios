#if DEBUG
import Foundation

/// Invented status and chronology records. No offer creation, delivery, action, compensation or link.
enum PreviewHiringOfferStatus {
    static func read(
        _ id: String, timeline: Bool, person: PreviewPerson, state: inout PreviewState
    ) -> PreviewReply {
        // The fixture admits its known broad Hiring reader only; real authority belongs to the server.
        guard PreviewHiring.may("pipeline", person, state), PreviewHiring.may("candidates", person, state) else {
            return .refusal(403, "forbidden")
        }
        let applications = state.rows(PreviewHiring.applicationTable, seed: PreviewHiringSeed.applications)
        guard applications.contains(where: { $0["id"].text == id }) else { return PreviewHiring.notFound() }
        var offer: PreviewJSON = switch id {
        case PreviewClock.id(7201): ["status": "draft", "deliveryState": "not_sent", "activated": false]
        case PreviewClock.id(7203): ["status": "signed", "deliveryState": "sent", "activated": true]
        default: .null
        }
        if timeline, offer != .null {
            let recorded = id == PreviewClock.id(7203)
            offer["sentAt"] = recorded ? "2026-12-20T08:00:00Z" : .null
            offer["candidateSignedAt"] = recorded ? "2026-12-21T13:00:00+02:00" : .null
            offer["expiresAt"] = recorded ? "2026-12-31T23:00:00Z" : .null
        }
        return .success(["applicationId": .string(id), "offer": offer])
    }
}
#endif
