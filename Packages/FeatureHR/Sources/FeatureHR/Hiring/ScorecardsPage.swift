import CoreNetwork
import DesignSystem
import SwiftUI

/// What each interviewer marked for one application.
struct ScorecardsPage: View {
    let model: CandidatesModel
    let application: UUID
    /// The server's answer for this application.
    let canScore: Bool
    let language: FiveAppLanguage
    @State private var cards = LiveLoad<[Scorecard]>()
    @State private var scoring: ScorecardFormModel?

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        List {
            if canScore {
                Button(copy("scorecard.add")) {
                    scoring = ScorecardFormModel(candidates: model, application: application)
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("scorecard-add")
            }
            if let value = cards.value {
                if value.isEmpty {
                    HiringNote(copy("scorecards.empty"))
                        .accessibilityIdentifier("scorecards-empty")
                }
                ForEach(value) { card($0) }
            }
            if cards.value == nil || cards.problem != nil {
                LiveStateView(cards, language: language, retry: load, content: { _ in
                    EmptyView()
                })
            }
        }
        .navigationTitle(copy("scorecards.title"))
        .task { await load() }
        .refreshable { await load() }
        .sheet(item: $scoring) { form in
            ScorecardFormView(form: form, language: language) { saved in
                scoring = nil
                if saved {
                    Task { await load() }
                }
            }
        }
    }

    private func load() async {
        if let problem = await cards.load({ [api = model.api, scope = model.scope, application] in
            await api.applicationScorecards(scope, application: application)
        }) {
            await model.tell(problem)
        }
    }

    private func card(_ card: Scorecard) -> some View {
        Section(copy.date(card.createdAt)) {
            HiringFact(copy("scorecards.by"), copy(card.isMine ? "scorecards.you" : "scorecards.colleague"))
            HiringFact(copy("scorecards.overall"), card.overall.map(copy.amount))
            HiringFact(
                copy("scorecards.recommendation"),
                card.recommendation.map { copy("recommendation.\($0.rawValue)") }
            )
            ForEach(Array(card.ratings.enumerated()), id: \.offset) { _, rating in
                HiringRowText(title: label(rating), lines: [
                    copy.format("scorecards.score", copy.amount(rating.score)), rating.note,
                ])
            }
        }
    }

    private func label(_ rating: Scorecard.Rating) -> String {
        (language == .arabic ? rating.arabicLabel : nil) ?? rating.label ?? rating.competency
    }
}
