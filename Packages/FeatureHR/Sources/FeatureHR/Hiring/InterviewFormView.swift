import CoreNetwork
import DesignSystem
import SwiftUI

struct InterviewFormView: View {
    @Bindable var form: InterviewFormModel
    let language: FiveAppLanguage
    let close: () -> Void

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        NavigationStack {
            Form {
                if form.isRetired {
                    Section {
                        HiringNote(LiveCopy.title(APIProblem(.denied), language: language), symbol: "lock.fill")
                            .accessibilityIdentifier("interview-form-retired")
                    }
                } else {
                    if form.original == nil {
                        who.disabled(form.isLocked || form.creation.savedEarlier)
                    }
                    when.disabled(form.isLocked || form.creation.savedEarlier)
                    sendSection
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.grouped)
            .tint(Color.five.primaryAction)
            .navigationTitle(copy(form.original == nil ? "interview.schedule" : "interview.action.reschedule"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("action.close"), action: close)
                        .accessibilityIdentifier("interview-form-close")
                }
            }
        }
        .environment(\.layoutDirection, language.layoutDirection)
        .interactiveDismissDisabled(form.isSending)
        .onChange(of: form.draft) { form.edited() }
    }

    private var who: some View {
        Section {
            field("interview.candidate", $form.candidateName, "interview-name")
            HiringFieldError(text: form.error("name").map { copy($0) })
            field("candidate.email", $form.candidateEmail, "interview-email")
                .fieldKeyboard(.email)
            HiringFieldError(text: form.error("email").map { copy($0) })
            field("interview.role", $form.roleTitle, "interview-role")
            field("interview.titleField", $form.title, "interview-title")
            Picker(copy("interview.kind"), selection: $form.kind) {
                ForEach(HiringInterview.Kind.bookable, id: \.self) { kind in
                    Text(copy.kind(kind)).tag(kind)
                }
            }
            .accessibilityIdentifier("interview-kind")
        }
    }

    private var when: some View {
        Section {
            Picker(copy("interview.zone"), selection: $form.zone) {
                ForEach(form.zones, id: \.identifier) { zone in
                    Text(FiveLocalization.isolateLTR(zone.identifier)).tag(zone)
                }
            }
            .accessibilityIdentifier("interview-zone")
            DatePicker(copy("interview.starts"), selection: $form.startsAt, in: Date()...)
                .environment(\.timeZone, form.zone)
                .environment(\.locale, FiveLocale.westernDigits(for: language.locale))
                .accessibilityIdentifier("interview-start")
            HiringFieldError(text: form.error("time").map { copy($0) })
            Picker(copy("interview.duration"), selection: $form.minutes) {
                ForEach(Set(InterviewFormModel.durations + [form.minutes]).sorted(), id: \.self) { minutes in
                    Text(copy.plural("minutes", minutes)).tag(minutes)
                }
            }
            field("interview.place", $form.place, "interview-place")
                .fieldKeyboard(.asTyped)
            HiringFieldError(text: form.error("place").map { copy($0) })
        }
    }

    private func field(_ key: String, _ value: Binding<String>, _ identifier: String) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(copy(key))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            TextField(copy(key), text: value)
                .accessibilityLabel(copy(key))
                .accessibilityIdentifier(identifier)
        }
    }

    private var sendSection: some View {
        Section {
            OnceWriteNotice(write: form.creation, language: language)
            if let update = form.update {
                InterviewIntentNotice(intent: update, language: language, retry: form.retryUpdate)
            }
            if form.isSending, form.update?.isSending != true {
                ProgressView(copy("action.saving"))
                    .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
            } else if form.canSave {
                FiveButton(copy("action.save")) {
                    Task {
                        await form.save()
                        if form.isSaved {
                            close()
                        }
                    }
                }
                .accessibilityIdentifier("interview-save")
            } else if form.original != nil, !form.isLocked, !form.isSaved, !form.isSending {
                HiringNote(copy("interview.changed"))
            }
        }
    }
}
