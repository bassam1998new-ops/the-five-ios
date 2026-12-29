import CoreNetwork
import DesignSystem
import SwiftUI

struct ReleaseNotesPage: View {
    let context: HRFeatureContext
    @State private var notes = LiveLoad<[ReleaseNote]>()

    private var copy: WorkCopy {
        WorkCopy(language: context.language, table: "ReleaseNotes")
    }

    var body: some View {
        List {
            RecordRows(load: notes, language: copy.language, retry: load) { notes in
                if notes.isEmpty {
                    FiveEmptyRow(systemName: "megaphone", text: copy("empty"))
                        .accessibilityIdentifier("release-notes-empty")
                }
                ForEach(notes) { note in
                    VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                        Text(note.title)
                            .font(Font.five.headline)
                            .foregroundStyle(Color.five.ink)
                        Text(note.summary)
                        Text([note.category, copy.day(note.releasedDay)].compactMap(\.self).joined(separator: " · "))
                    }
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("release-note")
                }
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .task(id: context.language) { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        await context.noteEmployeeProblem(
            notes.load { await context.api.releaseNotes(context.scope, arabic: context.isArabic) }
        )
    }
}
