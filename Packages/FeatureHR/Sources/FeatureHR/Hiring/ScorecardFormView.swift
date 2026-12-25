import CoreNetwork
import DesignSystem
import SwiftUI

struct ScorecardFormView: View {
    @Bindable var form: ScorecardFormModel
    let language: FiveAppLanguage
    /// True when the card was saved.
    let close: (Bool) -> Void

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        NavigationStack {
            Form {
                if form.templates.value == nil || form.templates.problem != nil {
                    LiveStateView(form.templates, language: language, retry: { await form.load() }, content: { _ in
                        EmptyView()
                    })
                }
                if let template = form.template {
                    ForEach(template.competencies) { competency in
                        section(competency).disabled(form.isLocked)
                    }
                    outcome.disabled(form.isLocked)
                    sendSection
                } else if form.templates.value != nil {
                    HiringNote(copy("scorecard.noTemplate"))
                        .accessibilityIdentifier("scorecard-no-template")
                }
            }
            .navigationTitle(copy("scorecard.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("action.close")) { close(false) }
                        .accessibilityIdentifier("scorecard-close")
                }
            }
        }
        .environment(\.layoutDirection, language.layoutDirection)
        .interactiveDismissDisabled(form.write.isSending)
        .task { await form.load() }
        .onChange(of: form.draft) { form.edited() }
    }

    private func section(_ competency: ScorecardTemplate.Competency) -> some View {
        let label = (language == .arabic ? competency.arabicLabel : nil) ?? competency.label
        return Section(label) {
            Picker(copy("scorecard.score"), selection: $form.scores[competency.key]) {
                Text(copy("scorecard.notScored")).tag(Int?.none)
                ForEach(1 ... 5, id: \.self) { score in
                    Text(copy.format("scorecards.score", copy.amount(Decimal(score)))).tag(Int?.some(score))
                }
            }
            .accessibilityLabel(copy.format("scorecard.scoreFor", label))
            .accessibilityIdentifier("scorecard-score-\(competency.key)")
            WorkTextField(
                label: copy("scorecard.note"), text: Binding(
                    get: { form.notes[competency.key] ?? "" },
                    set: { form.notes[competency.key] = $0 }
                ),
                identifier: "scorecard-note-\(competency.key)",
                error: form.isTooLong(competency.key) ? copy("scorecard.noteTooLong") : nil, lines: 1 ... 4
            )
        }
    }

    private var outcome: some View {
        Section {
            Picker(copy("scorecards.recommendation"), selection: $form.recommendation) {
                Text(copy("scorecard.noRecommendation")).tag(Scorecard.Recommendation?.none)
                ForEach(Scorecard.Recommendation.allCases, id: \.self) { value in
                    Text(copy("recommendation.\(value.rawValue)")).tag(Scorecard.Recommendation?.some(value))
                }
            }
            .accessibilityIdentifier("scorecard-recommendation")
        } footer: {
            Text(form.scored == 0 ? copy("scorecard.needOne") : copy.plural("scorecard.scored", form.scored))
        }
    }

    private var sendSection: some View {
        Section {
            LiveWriteNotice(form.write, language: language) { _ in close(true) }
            if form.write.isSending {
                ProgressView(copy("action.saving"))
                    .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
            } else if form.write.unconfirmedDraft == nil {
                FiveButton(copy("scorecard.send"), isDisabled: form.draft == nil) {
                    Task {
                        await form.send()
                        if form.write.isSaved {
                            close(true)
                        }
                    }
                }
                .accessibilityIdentifier("scorecard-send")
            }
        }
    }
}
