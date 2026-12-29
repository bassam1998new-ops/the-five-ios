#if DEBUG
import Foundation

/// Separate synthetic recorded events. Never derive history from an application's current stage.
enum PreviewHiringStageHistory {
    static func read(
        _ id: String, call: PreviewRequest, person: PreviewPerson, state: inout PreviewState
    ) -> PreviewReply {
        guard PreviewHiring.may("candidates", person, state) || PreviewHiring.may("pipeline", person, state)
        else { return .refusal(403, "forbidden") }
        let applications = state.rows(PreviewHiring.applicationTable, seed: PreviewHiringSeed.applications)
        guard let application = applications.first(where: { $0["id"].text == id }),
              application["archivedAt"] == .null,
              let candidate = application["candidateId"].text, let role = application["roleId"].text,
              state.rows(PreviewHiring.candidateTable, seed: PreviewHiringSeed.candidates)
                  .contains(where: { $0["id"].text == candidate && $0["archivedAt"] == .null })
        else { return PreviewHiring.notFound() }
        guard let limit = Int(call.query["limit"] ?? "50"), (1 ... 100).contains(limit),
              let offset = Int(call.query["offset"] ?? "0"), (0 ... 100_000).contains(offset)
        else { return PreviewHiring.invalid() }
        let records = state.rows("hiring.stage-events", seed: seed).filter { $0["applicationId"].text == id }
        let slice = Array(records.dropFirst(offset).prefix(limit))
        let next = offset + slice.count
        let events = slice.map { row -> PreviewJSON in
            ["id": row["id"], "fromStage": row["fromStage"], "toStage": row["toStage"], "at": row["at"]]
        }
        return .success([
            "applicationId": .string(id), "candidateId": .string(candidate), "roleId": .string(role),
            "events": .array(events),
            "page": [
                "offset": .number(Double(offset)), "limit": .number(Double(limit)),
                "nextOffset": next < records.count ? .number(Double(next)) : .null,
            ],
        ])
    }

    private static func seed() -> [PreviewJSON] {
        [
            event(7503, application: 7201, from: "applied", to: "screen", days: -4),
            event(7502, application: 7201, from: nil, to: "applied", days: -12),
            event(7501, application: 7203, from: "offer", to: "placed", days: -4),
        ]
    }

    private static func event(
        _ id: Int, application: Int, from: String?, to: String, days: Int
    ) -> PreviewJSON {
        [
            "id": .string(PreviewClock.id(id)), "applicationId": .string(PreviewClock.id(application)),
            "fromStage": from.map(PreviewJSON.string) ?? .null, "toStage": .string(to),
            "at": .string(PreviewClock.instant(days)),
        ]
    }
}
#endif
