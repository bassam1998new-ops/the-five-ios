#if DEBUG
import Foundation

/// The photos and videos of a waiting correction, for the sample person who may decide it.
extension PreviewApprovals {
    static func proof(
        _ call: PreviewRequest, _ person: PreviewPerson, _ state: inout PreviewState
    ) -> PreviewReply? {
        guard let pieces = call.pieces(after: "/v1/attendance/corrections"), (2 ... 3).contains(pieces.count),
              pieces[1] == "evidence"
        else { return nil }
        guard state.features.contains("correction_proof") else {
            return .refusal(501, "not_available", "This is not available in the app yet.")
        }
        let missing = PreviewReply.refusal(404, "not_found", "This was not found.")
        let rows = correctionRows(&state)
        guard let row = rows.first(where: { $0["id"].text == pieces[0] }), row["status"] == "pending",
              visible(row, person, state)
        else { return missing }
        let received = row["evidenceRequest"]["received"].items.compactMap(\.text)
        guard !received.isEmpty else { return missing }
        let files = received.filter { $0 != "gps" }.enumerated().map { index, kind in
            (id: PreviewClock.id(9700 + index), isVideo: kind == "video")
        }
        if pieces.count == 2 {
            let items = files.map { file -> PreviewJSON in
                [
                    "id": .string(file.id), "kind": file.isVideo ? "video" : "image",
                    "createdAt": .string(PreviewClock.instant(-1)),
                ]
            }
            return .success(["items": .array(items)])
        }
        guard let file = files.first(where: { $0.id == pieces[2] }) else { return missing }
        return file.isVideo ? .file(sampleVideo, "video/mp4") : .file(samplePhoto, "image/png")
    }

    /// A drawn door with its card reader.
    private static let samplePhoto = Data(base64Encoded: """
    iVBORw0KGgoAAAANSUhEUgAAADAAAABABAMAAACuDul1AAAAD1BMVEXW3ut4hqBKXIDyxGAoMEJQE5EbAAAAYElEQVR42mNgGB6A
    kYGBgYHBBUnkzwEGBgYGBiZcOlgg1D24AJMMA34doxKDS4IFi5gLA8MeEo16jykhiEMHI4MATJpIO/4zfMBh+XvyPLhnNDEMwpQo
    iFEeCSJTw9fnAI+zCWMaj9pfAAAAAElFTkSuQmCC
    """, options: .ignoreUnknownCharacters) ?? Data()

    /// Only the head of an MP4. It is enough to be taken for one, not to play.
    private static let sampleVideo = Data([0, 0, 0, 24]) + Data("ftypisom".utf8)
}
#endif
