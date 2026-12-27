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
    private(set) var consumedOffset = 0
    @ObservationIgnored private var generation = UUID()

    init(pageSize: Int = 50) {
        self.pageSize = min(Self.maximumPage, max(1, pageSize))
    }

    var hasMore: Bool {
        guard let value = load.value else { return false }
        return consumedOffset < value.total
    }

    var isPartial: Bool { load.value.map { $0.rows.count < $0.total } == true }

    /// Waits for the person to stop typing. False when another question has replaced this one.
    func settle(_ question: Question, debounce: Duration = .milliseconds(350)) async -> Bool {
        if let asked, asked.search != question.search, debounce > .zero {
            try? await Task.sleep(for: debounce)
        }
        return !Task.isCancelled
    }

    /// Reads from the first raw offset. Distinct mapped rows never determine that offset.
    func reload(_ question: Question, atLeast: Int = 0, read: Read) async -> APIProblem? {
        let fresh = asked.map { $0 != question } ?? false
        let shown = fresh ? 0 : load.value?.rows.count ?? 0
        let wanted = max(shown, atLeast, pageSize)
        let ticket = UUID()
        generation = ticket
        if fresh { consumedOffset = 0 }
        asked = question
        isLoadingMore = false
        moreProblem = nil
        let problem = await load.load(fresh: fresh) {
            let result = await collectPages(question, wanted, read)
            guard generation == ticket, !Task.isCancelled else { return .failure(APIProblem(.unreachable)) }
            return result.map { page in
                consumedOffset = page.offset
                return page.rows
            }
        }
        if generation == ticket, load.value != nil { hasLoaded = true }
        return problem
    }

    func loadMore(read: Read) async -> APIProblem? {
        guard !isLoadingMore, !load.isLoading, hasMore, let previous = load.value, let question = asked else {
            return nil
        }
        let ticket = generation
        let offset = consumedOffset
        isLoadingMore = true
        moreProblem = nil
        let result = await read(question, pageSize, offset)
        guard generation == ticket else { return nil }
        isLoadingMore = false
        guard question == asked, !load.isLoading, !Task.isCancelled else { return nil }
        switch result {
        case let .success(page):
            guard let consumed = advance(page, offset: offset, limit: pageSize), page.total == previous.total else {
                moreProblem = APIProblem(.conflict)
                return moreProblem
            }
            consumedOffset = consumed
            var known = Set(previous.rows.map(\.id))
            let added = page.rows.filter { known.insert($0.id).inserted }
            load.replace(Rows(rows: previous.rows + added, total: page.total))
            return nil
        case let .failure(problem):
            moreProblem = problem
            return problem
        }
    }

    private struct Collected {
        let rows: Rows
        let offset: Int
    }

    /// These endpoints apply a raw offset and limit before mapping and return the raw count.
    /// A short or duplicate-only mapped page cannot be called full history.
    private func advance(_ page: Rows, offset: Int, limit: Int) -> Int? {
        guard offset >= 0, offset <= Int.max - limit, page.total >= offset,
              page.rows.count <= limit, page.rows.count <= page.total - offset
        else { return nil }
        return min(page.total, offset + limit)
    }

    /// Reads page after page until the requested number of distinct rows or the raw end.
    func collect(_ question: Question, _ wanted: Int, _ read: Read) async -> Result<Rows, APIProblem> {
        await collectPages(question, wanted, read).map(\.rows)
    }

    private func collectPages(_ question: Question, _ wanted: Int,
                              _ read: Read) async -> Result<Collected, APIProblem>
    {
        var rows: [Rows.Row] = []
        var known: Set<UUID> = []
        var offset = 0
        var total: Int?
        // A bounded first load; user can explicitly request later pages.
        for _ in 0 ..< 50 {
            let limit = min(max(1, wanted - rows.count), Self.maximumPage)
            let result = await read(question, limit, offset)
            guard case let .success(page) = result else {
                return result.map { Collected(rows: $0, offset: offset) }
            }
            guard !Task.isCancelled, let next = advance(page, offset: offset, limit: limit),
                  total == nil || total == page.total else { return .failure(APIProblem(.conflict)) }
            total = page.total
            rows += page.rows.filter { known.insert($0.id).inserted }
            offset = next
            if offset == page.total || rows.count >= wanted { break }
        }
        return .success(Collected(rows: Rows(rows: rows, total: total ?? 0), offset: offset))
    }

    func retire(_ problem: APIProblem? = nil) {
        generation = UUID()
        asked = nil
        consumedOffset = 0
        isLoadingMore = false
        hasLoaded = false
        moreProblem = nil
        load.retire(problem)
    }

    func refuse(_ problem: APIProblem) async {
        generation = UUID()
        consumedOffset = 0
        isLoadingMore = false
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
        if pages.isPartial, let value = pages.load.value {
            HiringNote(copy.format("list.partial", copy.number(value.rows.count), copy.number(value.total)))
            if let problem = pages.moreProblem {
                LiveProblemView(problem: problem, language: language) { await more() }
            }
            if pages.hasMore {
                Button(copy(pages.isLoadingMore ? "list.loadingMore" : "list.more")) {
                    Task { await more() }
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .disabled(pages.isLoadingMore)
                .accessibilityIdentifier("hiring-more")
            }
        }
    }
}
