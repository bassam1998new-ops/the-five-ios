import CoreNetwork
import Foundation

/// A summary of the scorecards this actor was actually allowed to read, not a ranking.
struct RoleComparisonPanel: Equatable, Sendable {
    struct Competency: Equatable, Sendable, Identifiable {
        let id: String
        let label: String?
        let arabicLabel: String?
        let mean: Decimal
    }

    let count: Int
    let mean: Decimal?
    let votes: [Scorecard.Recommendation: Int]
    let rubric: [Competency]

    init?(_ cards: [Scorecard]) {
        guard Set(cards.map(\.id)).count == cards.count else { return nil }
        guard cards.allSatisfy({ card in
            card.overall.map { (1 ... 5).contains($0) } != false
                && Set(card.ratings.map(\.competency)).count == card.ratings.count
                && card.ratings.allSatisfy { !$0.competency.isEmpty && (1 ... 5).contains($0.score) }
        }) else { return nil }
        count = cards.count
        mean = Self.average(cards.compactMap(\.overall))
        votes = Dictionary(grouping: cards.compactMap(\.recommendation), by: { $0 }).mapValues(\.count)
        let ratings = Dictionary(grouping: cards.flatMap(\.ratings), by: \.competency)
        rubric = ratings.keys.sorted().compactMap { key in
            guard let marks = ratings[key], let average = Self.average(marks.map(\.score)) else { return nil }
            let labels = Set(marks.compactMap(\.label))
            let arabic = Set(marks.compactMap(\.arabicLabel))
            return Competency(
                id: key, label: labels.count == 1 ? labels.first : nil,
                arabicLabel: arabic.count == 1 ? arabic.first : nil, mean: average
            )
        }
    }

    private static func average(_ values: [Decimal]) -> Decimal? {
        guard !values.isEmpty else { return nil }
        var sum = values.reduce(0, +) / Decimal(values.count)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &sum, 1, .plain)
        return rounded
    }
}
