import CoreNetwork
import DesignSystem
import Observation
import SwiftUI

/// A change that ends the same way when repeated, on a route that takes no idempotency key.
/// A lost answer is never resent: the record is read again to see whether the change is there.
@MainActor
@Observable
final class RepeatableWrite {
    /// Reads the record again. True when it already shows the change.
    typealias Check = @MainActor () async -> Result<Bool, APIProblem>

    enum Phase: Equatable {
        case idle
        case sending
        case saved
        case refused(APIProblem)
        /// The answer was lost. This is what reading the record again showed.
        case found(Bool)
        /// The answer was lost and the record could not be read.
        case unchecked
    }

    private(set) var phase = Phase.idle
    @ObservationIgnored private var check: Check?

    var isSending: Bool {
        phase == .sending
    }

    /// Nothing else is sent while the last change is unknown.
    var isLocked: Bool {
        phase == .sending || phase == .unchecked
    }

    @discardableResult
    func run<Receipt: Sendable>(
        _ send: @MainActor () async -> Result<Receipt, APIProblem>, check: @escaping Check
    ) async -> Result<Receipt, APIProblem>? {
        guard !isLocked else { return nil }
        phase = .sending
        let result = await send()
        switch result {
        case .success:
            phase = .saved
        case let .failure(problem) where problem.leavesWriteUnconfirmed:
            self.check = check
            phase = .unchecked
            await checkAgain()
        case let .failure(problem):
            phase = .refused(problem)
        }
        return result
    }

    func checkAgain() async {
        guard phase == .unchecked, let check else { return }
        phase = .sending
        switch await check() {
        case let .success(isThere):
            phase = .found(isThere)
        case let .failure(problem):
            phase = problem.kind == .notFound ? .refused(problem) : .unchecked
        }
    }

    /// A new edit makes an earlier answer out of date.
    func edited() {
        if !isLocked {
            phase = .idle
        }
    }
}

struct RepeatableWriteNotice: View {
    let write: RepeatableWrite
    let language: FiveAppLanguage

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        switch write.phase {
        case .idle, .sending, .saved:
            EmptyView()
        case let .refused(problem):
            failure(problem.message ?? LiveCopy.title(problem, language: language))
                .accessibilityIdentifier("write-refused")
        case .found(true):
            Label(copy("recheck.saved"), systemImage: "checkmark.circle")
                .accessibilityIdentifier("write-found")
        case .found(false):
            failure(copy("recheck.notSaved"))
                .accessibilityIdentifier("write-not-found")
        case .unchecked:
            failure(copy("recheck.failed"))
                .accessibilityIdentifier("write-unchecked")
            Button(copy("recheck.action")) {
                Task { await write.checkAgain() }
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier("write-check")
        }
    }

    private func failure(_ text: String) -> some View {
        Text(text)
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.destructive)
            .fixedSize(horizontal: false, vertical: true)
    }
}
