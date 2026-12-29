import CoreNetwork
import DesignSystem
import SwiftUI

struct ScorecardFormView: View {
    private enum Confirmation {
        case select(UUID?)
        case send
    }

    @Bindable var form: ScorecardFormModel
    let language: FiveAppLanguage
    /// True when the card was saved.
    let close: (Bool) -> Void
    @State private var confirmation: Confirmation?

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        NavigationStack {
            Form {
                if let problem = form.admissionProblem ?? form.permission.problem {
                    LiveProblemView(problem: problem, language: language) { await form.load() }
                }
                if !form.mayScore, form.templates.value == nil {
                    if form.checking { ProgressView(copy("scorecard.checking")) }
                } else if form.mayScore || form.checking {
                    templateSection
                    if let template = form.template {
                        ForEach(template.competencies) { competency in
                            section(competency).disabled(form.isLocked || form.templates.problem != nil)
                        }
                        outcome.disabled(form.isLocked || form.templates.problem != nil)
                    }
                }
                sendSection
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.grouped)
            .tint(Color.five.primaryAction)
            .navigationTitle(copy("scorecard.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("action.close")) { close(false) }
                        .disabled(!form.canClose)
                        .accessibilityIdentifier("scorecard-close")
                }
            }
            .confirmationDialog(
                confirmationTitle, isPresented: Binding(get: { confirmation != nil }, set: {
                    if !$0 { confirmation = nil }
                }), titleVisibility: .visible
            ) {
                if let confirmation {
                    switch confirmation {
                    case let .select(template):
                        Button(copy("scorecard.switchTemplate"), role: .destructive) { form.select(template) }
                    case .send:
                        Button(copy("scorecard.send")) { send() }
                    }
                }
                Button(copy("action.cancel"), role: .cancel) {}
            }
        }
        .environment(\.layoutDirection, language.layoutDirection)
        .interactiveDismissDisabled(!form.canClose)
        .task { await form.load() }
        .onChange(of: form.draft) { form.edited() }
    }

    private var confirmationTitle: String {
        if let confirmation, case .select = confirmation { return copy("scorecard.switchConfirm") }
        return copy.format("scorecard.sendConfirm", form.template?.name ?? "")
    }

    @ViewBuilder
    private var templateSection: some View {
        if form.templates.value == nil || form.templates.problem != nil {
            LiveStateView(form.templates, language: language, retry: { await form.load() }, content: { _ in
                EmptyView()
            })
        }
        if let templates = form.templates.value {
            Section {
                if templates.isEmpty {
                    HiringNote(copy("scorecard.noTemplate"))
                        .accessibilityIdentifier("scorecard-no-template")
                } else {
                    Picker(copy("scorecard.template"), selection: Binding(
                        get: { form.selectedTemplateID },
                        set: { next in
                            if form.hasWork, next != form.selectedTemplateID {
                                confirmation = .select(next)
                            } else {
                                form.select(next)
                            }
                        }
                    )) {
                        Text(copy("scorecard.chooseTemplate")).tag(UUID?.none)
                        ForEach(templates) { template in
                            Text(template.name).tag(UUID?.some(template.id))
                        }
                    }
                    .pickerStyle(.menu)
                    .disabled(form.isLocked || form.templates.problem != nil)
                    .accessibilityIdentifier("scorecard-template-picker")
                }
                if form.changedTemplate {
                    HiringNote(copy("scorecard.templateChanged"))
                        .accessibilityIdentifier("scorecard-template-changed")
                }
            }
        }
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
                error: noteError(competency.key), lines: 1 ... 4
            )
        }
    }

    private func noteError(_ key: String) -> String? {
        if form.isTooLong(key) { return copy("scorecard.noteTooLong") }
        return form.hasUnscoredNote(key) ? copy("scorecard.noteNeedsScore") : nil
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
            if let problem = form.write.problem {
                HiringFieldError(text: problem.message ?? copy("scorecard.sendFailed"))
            }
            if form.checking || form.write.isSending {
                ProgressView(copy("action.saving"))
                    .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
            } else if form.write.unconfirmedDraft != nil {
                HiringNote(copy("scorecard.unconfirmed"))
                FiveButton(copy("recheck.action")) { send() }
                    .accessibilityIdentifier("scorecard-retry")
            } else if form.mayScore, form.template != nil {
                FiveButton(copy("scorecard.send"), isDisabled: form.draft == nil) {
                    confirmation = .send
                }
                .accessibilityIdentifier("scorecard-send")
            }
        }
    }

    private func send() {
        Task {
            await form.send()
            if form.write.isSaved { close(true) }
        }
    }
}
