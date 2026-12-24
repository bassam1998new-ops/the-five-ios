import CoreContracts
import CoreNetwork
import Foundation
import Observation

/// One search while its sheet is open. Nothing typed is kept afterwards.
@MainActor
@Observable
public final class SearchModel {
    public static let limit = 30

    public let context: HRFeatureContext
    public let results = LiveLoad<[SearchHit]>()
    public var text = ""
    private var answered: String?
    @ObservationIgnored private var ticket = UUID()

    public init(context: HRFeatureContext) {
        self.context = context
    }

    /// Where a kind of result opens in this space. Nil means it is never shown.
    public static func destination(for kind: SearchKind, context: HRFeatureContext) -> HRSpaceDestination? {
        let page: HRSpaceDestination? = switch (context.space, kind) {
        case (.management, .people): .management(.people)
        case (.management, .tasks): .management(.tasks)
        case (.management, .projects): .management(.projects)
        case (.management, .documents): .management(.documents)
        case (.management, .support): .management(.support)
        case (.employee, .documents): .employee(.documents)
        default: nil
        }
        return page.flatMap { context.can($0) ? $0 : nil }
    }

    public static func kinds(_ context: HRFeatureContext) -> [SearchKind] {
        SearchKind.allCases.filter { destination(for: $0, context: context) != nil }
    }

    public static func isAvailable(_ context: HRFeatureContext) -> Bool {
        context.features.contains("search") && !kinds(context).isEmpty
    }

    public var question: String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var isReady: Bool {
        (2 ... 100).contains(question.utf16.count)
    }

    /// Only the answer to what is typed now.
    public var hasAnswer: Bool {
        isReady && answered == question
    }

    public var groups: [(kind: SearchKind, hits: [SearchHit])] {
        guard hasAnswer, let hits = results.value else { return [] }
        return Self.kinds(context).compactMap { kind in
            let group = hits.filter { $0.kind == kind }
            return group.isEmpty ? nil : (kind, group)
        }
    }

    public func search(debounce: Duration = .milliseconds(350)) async {
        // Coming back to the sheet must not ask the same question again.
        guard !(hasAnswer && results.problem == nil) else { return }
        let current = UUID()
        ticket = current
        answered = nil
        guard isReady else { return }
        if debounce > .zero {
            try? await Task.sleep(for: debounce)
        }
        guard !Task.isCancelled, ticket == current else { return }
        let asked = question
        let kinds = Self.kinds(context)
        let problem = await results.load(fresh: true) {
            await context.api.search(context.scope, text: asked, kinds: kinds, limit: Self.limit)
        }
        guard ticket == current else { return }
        context.noteEmployeeProblem(problem)
        answered = asked
    }
}
