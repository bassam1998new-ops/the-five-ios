import CoreNetwork
import DesignSystem
import SwiftUI

/// What each interviewer marked for one application.
struct ScorecardsPage: View {
    let model: CandidatesModel
    let candidate: UUID
    let application: UUID
    let language: FiveAppLanguage
    @State private var cards = LiveLoad<[Scorecard]>()
    @State private var scoring: ScorecardFormModel?
    @State private var permission = LiveLoad<Bool>()
    @State private var showsScoring = false
    @State private var savedReceipt: UUID?
    @State private var savedEarlier = false

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        List {
            if permission.value == true, permission.problem == nil, cards.value != nil, cards.problem == nil {
                Button(copy(scoring?.write.unconfirmedDraft == nil ? "scorecard.add" : "scorecard.resume")) {
                    scoring = scoring ?? ScorecardFormModel(
                        candidates: model, candidate: candidate, application: application
                    )
                    showsScoring = true
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("scorecard-add")
            }
            if let problem = permission.problem, cards.value != nil, !problem.removesAccess {
                LiveProblemView(problem: problem, language: language, retry: load)
            }
            if let value = cards.value {
                if let savedReceipt {
                    let found = cards.problem == nil && !cards.isLoading
                        && value.contains { $0.id == savedReceipt && $0.isMine }
                    HiringNote(
                        copy(found ? "scorecard.savedVerified" : "scorecard.savedRefresh"), symbol: "checkmark.circle"
                    )
                    .accessibilityIdentifier(found ? "scorecard-receipt-verified" : "scorecard-receipt")
                } else if savedEarlier {
                    HiringNote(copy("scorecard.savedEarlier"))
                        .accessibilityIdentifier("scorecard-receipt")
                }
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
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .navigationTitle(copy("scorecards.title"))
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $showsScoring, onDismiss: closeForm) {
            if let scoring {
                ScorecardFormView(form: scoring, language: language) { saved in
                    if saved {
                        savedReceipt = scoring.receiptID
                        savedEarlier = scoring.receiptID == nil
                    }
                    showsScoring = false
                }
            }
        }
    }

    private func closeForm() {
        let saved = scoring?.write.isSaved == true
        if scoring?.write.unconfirmedDraft == nil { scoring = nil }
        if saved { Task { await load() } }
    }

    private func load() async {
        if let problem = await permission.load(fresh: true, { [model, candidate, application] in
            await model.scorecardPermission(candidate: candidate, application: application)
        }), problem.removesAccess || problem.kind == .notFound {
            await model.tell(problem)
            await cards.refuse(problem)
            await scoring?.retire(problem)
            scoring = nil
            showsScoring = false
            savedReceipt = nil
            savedEarlier = false
            return
        }
        if permission.problem == nil, permission.value == false {
            await scoring?.retire(APIProblem(.denied))
            scoring = nil
            showsScoring = false
        }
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
