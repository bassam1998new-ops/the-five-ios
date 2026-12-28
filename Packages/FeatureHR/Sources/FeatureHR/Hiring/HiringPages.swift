import CoreNetwork
import DesignSystem
import Foundation
import Observation
import SwiftUI

/// What a hiring list asks the server for. Lists without filters ask nothing.
protocol HiringQuestion: Equatable, Sendable {
    var search: String { get }
}

struct HiringNoQuestion: HiringQuestion {
    var search: String {
        ""
    }
}

/// One hiring list: the server answers the question, a page at a time.
@MainActor
@Observable
final class HiringPages<Question: HiringQuestion, Rows: HiringList> where Rows.Row.ID == UUID {
    typealias Read = @MainActor (Question, _ limit: Int, _ offset: Int) async -> Result<Rows, APIProblem>

    /// The most rows one request may ask for.
    static var maximumPage: Int {
        100
    }

    /// For choices and dates that are wrong when cut short. Read in full, up to this many.
    static var everything: Int {
        500
    }

    let load = LiveLoad<Rows>()
    private(set) var isLoadingMore = false
    private(set) var moreProblem: APIProblem?
    /// True once an answer arrived, so the filters stay while another question is asked.
    private(set) var hasLoaded = false
    @ObservationIgnored let pageSize: Int
    @ObservationIgnored private var asked: Question?

    init(pageSize: Int = 50) {
        self.pageSize = pageSize
    }

    var hasMore: Bool {
        guard let value = load.value else { return false }
        return value.rows.count < value.total
    }

    /// Waits for the person to stop typing. False when another question has replaced this one.
    func settle(_ question: Question, debounce: Duration = .milliseconds(350)) async -> Bool {
        if let asked, asked.search != question.search, debounce > .zero {
            try? await Task.sleep(for: debounce)
        }
        return !Task.isCancelled
    }

    /// Reads from the first row: the rows already shown, one page, or `atLeast`, whichever is most.
    func reload(_ question: Question, atLeast: Int = 0, read: Read) async -> APIProblem? {
        let fresh = asked.map { $0 != question } ?? false
        let shown = fresh ? 0 : load.value?.rows.count ?? 0
        let wanted = max(shown, atLeast, pageSize)
        asked = question
        moreProblem = nil
        let problem = await load.load(fresh: fresh) { await collect(question, wanted, read) }
        if load.value != nil {
            hasLoaded = true
        }
        return problem
    }

    func loadMore(read: Read) async -> APIProblem? {
        guard !isLoadingMore, !load.isLoading, hasMore, let page = load.value, let question = asked else {
            return nil
        }
        isLoadingMore = true
        moreProblem = nil
        let result = await read(question, pageSize, page.rows.count)
        isLoadingMore = false
        // A newer question or refresh makes this page meaningless.
        guard question == asked, !load.isLoading, load.value == page else { return nil }
        switch result {
        case let .success(next):
            let known = Set(page.rows.map(\.id))
            let added = next.rows.filter { !known.contains($0.id) }
            // Nothing new means the list moved under us; stop asking for more.
            load.replace(Rows(rows: page.rows + added, total: added.isEmpty ? page.rows.count : next.total))
            return nil
        case let .failure(problem):
            moreProblem = problem
            return problem
        }
    }

    /// Reads page after page until `wanted` rows or the end. One failed page fails the read.
    func collect(_ question: Question, _ wanted: Int, _ read: Read) async -> Result<Rows, APIProblem> {
        var rows: [Rows.Row] = []
        var known: Set<UUID> = []
        var offset = 0
        while true {
            let result = await read(question, min(wanted - rows.count, Self.maximumPage), offset)
            guard case let .success(page) = result else { return result }
            rows += page.rows.filter { known.insert($0.id).inserted }
            offset += page.rows.count
            if page.rows.isEmpty || offset >= page.total || rows.count >= wanted {
                return .success(Rows(rows: rows, total: offset >= page.total ? rows.count : page.total))
            }
        }
    }

    func refuse(_ problem: APIProblem) async {
        hasLoaded = false
        moreProblem = nil
        await load.refuse(problem)
    }
}

/// How much of a list is shown, and the way to read on.
struct HiringMore<Question: HiringQuestion, Rows: HiringList>: View where Rows.Row.ID == UUID {
    let pages: HiringPages<Question, Rows>
    let language: FiveAppLanguage
    let more: () async -> Void

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        if pages.hasMore, let value = pages.load.value {
            HiringNote(copy.format("list.partial", copy.number(value.rows.count), copy.number(value.total)))
            if let problem = pages.moreProblem {
                LiveProblemView(problem: problem, language: language) { await more() }
            }
            Button(copy(pages.isLoadingMore ? "list.loadingMore" : "list.more")) {
                Task { await more() }
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .disabled(pages.isLoadingMore)
            .accessibilityIdentifier("hiring-more")
        }
    }
}
