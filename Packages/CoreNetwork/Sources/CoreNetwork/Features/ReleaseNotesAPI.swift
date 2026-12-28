import CoreAuth
import Foundation

public struct ReleaseNote: Sendable, Equatable, Identifiable {
    public let id: String
    public let title: String
    public let summary: String
    public let category: String?
    public let releasedDay: String
}

public extension LiveAPI {
    /// The words in the person's language; the other language is not kept.
    func releaseNotes(_ scope: SessionScope, arabic: Bool) async -> Result<[ReleaseNote], APIProblem> {
        await read(scope) { client in
            let data = try await client.listReleaseNotes(query: .init(locale: arabic ? .ar : .en, limit: 50))
                .ok.body.json.data
            return try data.notes.map { note in
                try ReleaseNote(
                    id: note.key, title: arabic ? note.titleAr : note.titleEn,
                    summary: arabic ? note.summaryAr : note.summaryEn,
                    category: WorkToolsWire.text(arabic ? note.categoryAr : note.categoryEn),
                    releasedDay: ServerDate.isDay(note.releasedAt)
                        ? note.releasedAt : WorkplaceTime.day(of: AttendanceWire.instant(note.releasedAt))
                )
            }
        }
    }
}
