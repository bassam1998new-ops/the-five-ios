import CoreNetwork
import DesignSystem
import Observation
import SwiftUI

/// A change whose route takes no idempotency key. Sending it again could save it twice, so a lost
/// answer is never resent: the page loads again and the person looks first.
@MainActor
@Observable
final class OnceWrite {
    enum Phase: Equatable {
        case idle
        case sending
        case refused(APIProblem)
        case unconfirmed
    }

    private(set) var phase = Phase.idle

    var isSending: Bool {
        phase == .sending
    }

    /// A form stays locked while its answer is unknown.
    var isLocked: Bool {
        phase == .sending || phase == .unconfirmed
    }

    var problem: APIProblem? {
        if case let .refused(problem) = phase {
            return problem
        }
        return nil
    }

    /// - Parameter reload: runs after a confirmed change and whenever the screen may now be wrong.
    @discardableResult
    func run<Receipt: Sendable>(
        _ context: HRFeatureContext, reload: @MainActor () async -> Void,
        reports: @MainActor () -> Bool = { true }, _ send: @MainActor () async -> Result<Receipt, APIProblem>
    ) async -> Receipt? {
        guard !isSending else { return nil }
        phase = .sending
        switch await send() {
        case let .success(receipt):
            phase = .idle
            await reload()
            return receipt
        case let .failure(problem):
            phase = problem.leavesWriteUnconfirmed ? .unconfirmed : .refused(problem)
            if reports() { context.noteEmployeeProblem(problem) }
            if problem.leavesWriteUnconfirmed || [.conflict, .notFound].contains(problem.kind) {
                await reload()
            }
            return nil
        }
    }

    func clear() {
        if phase != .sending {
            phase = .idle
        }
    }
}

struct OnceWriteNotice: View {
    let write: OnceWrite
    let language: FiveAppLanguage

    private var copy: WorkCopy {
        WorkCopy(language: language, table: "WorkTools")
    }

    var body: some View {
        switch write.phase {
        case .idle, .sending:
            EmptyView()
        case let .refused(problem):
            notice(
                problem.message ?? (problem.kind == .conflict
                    ? copy("write.changed")
                    : LiveCopy.title(problem, language: language)),
                identifier: "write-refused"
            )
        case .unconfirmed:
            notice(copy("write.unconfirmed"), identifier: "write-unconfirmed")
        }
    }

    private func notice(_ text: String, identifier: String) -> some View {
        Text(text)
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.destructive)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(identifier)
    }
}
