import CoreNetwork
import DesignSystem
import Foundation
import Observation
import SwiftUI

@MainActor
@Observable
final class ApplicationInterviewTimeDraft {
    let original: HiringInterview
    var start: Date
    var duration: Int
    var place: String

    init(_ row: HiringInterview) {
        original = row
        let now = Date()
        start = row.startsAt.flatMap { $0 > now ? $0 : nil } ?? now.addingTimeInterval(60 * 60)
        if let from = row.startsAt, let to = row.endsAt, to > from {
            duration = max(1, Int(to.timeIntervalSince(from) / 60))
        } else {
            duration = 60
        }
        place = row.locationOrLink ?? ""
    }

    var id: UUID {
        original.id
    }

    var draft: ApplicationInterviewDraft? {
        let clean = place.trimmingCharacters(in: .whitespacesAndNewlines)
        let end = start.addingTimeInterval(Double(duration) * 60)
        let value = ApplicationInterviewDraft(
            original, change: .reschedule(startsAt: start, endsAt: end, locationOrLink: clean)
        )
        return value.canApply(to: original) ? value : nil
    }
}

struct ApplicationInterviewTimeEditor: View {
    @Bindable var draft: ApplicationInterviewTimeDraft
    let language: FiveAppLanguage
    let review: (ApplicationInterviewDraft) -> Void
    let cancel: () -> Void

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        DatePicker(copy("interview.starts"), selection: $draft.start, in: Date()...)
            .environment(\.timeZone, WorkplaceTime.zone)
            .environment(\.locale, FiveLocale.westernDigits(for: language.locale))
            .accessibilityIdentifier("application-interview-start")
        Picker(copy("interview.duration"), selection: $draft.duration) {
            ForEach(Set(InterviewFormModel.durations + [draft.duration]).sorted(), id: \.self) {
                Text(copy.plural("minutes", $0)).tag($0)
            }
        }
        .accessibilityIdentifier("application-interview-duration")
        WorkTextField(label: copy("interview.place"), text: $draft.place, identifier: "application-interview-place")
        HiringNote(copy("applicationInterview.cairo"))
        if draft.draft == nil {
            HiringNote(copy("applicationInterview.invalid"))
                .accessibilityIdentifier("application-interview-invalid")
        }
        Button(copy("applicationInterview.review")) {
            if let value = draft.draft { review(value) }
        }
        .frame(minHeight: CGFloat.five.minTapTarget)
        .disabled(draft.draft == nil)
        .accessibilityIdentifier("application-interview-review")
        Button(copy("action.cancel"), role: .cancel, action: cancel)
            .frame(minHeight: CGFloat.five.minTapTarget)
    }
}
