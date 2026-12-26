import CoreNetwork
import Foundation
import Observation

@MainActor
@Observable
final class PayrollPayItemsModel {
    let context: HRFeatureContext
    let subject: PayItemSubject
    let list = LiveLoad<PayrollPayItems>()
    let write: SafeWrite<PayItemIntent, Int>
    private(set) var review: PayItemIntent?
    private(set) var changed = false
    private(set) var busy = false
    private var receivedVersion: Int?

    init(context: HRFeatureContext, subject: PayItemSubject) {
        self.context = context
        self.subject = subject
        write = PayrollSession.of(context).payItemWrite(for: subject)
    }

    var eligible: Bool {
        context.space == .management && context.has(.payroll) &&
            (context.can(.management(.payrollOverview)) || context.can(.management(.payrollRuns)) ||
                context.can(.management(.payrollHistory)))
    }

    var canOffer: Bool {
        eligible && !busy && !list.isLoading && list.problem == nil && list.value != nil &&
            list.value?.blocked == nil && !write.isSending && write.unconfirmedDraft == nil
    }

    func load() async {
        let error = await list.load {
            guard eligible else { return .failure(APIProblem(.denied)) }
            return await context.api.payItems(context.scope, subject)
        }
        if let error, [.signedOut, .denied, .notAvailable, .notFound, .updateRequired].contains(error.kind) {
            write.retire()
            review = nil
            receivedVersion = nil
            _ = await list.load(fresh: true) { .failure(error) }
            context.noteEmployeeProblem(error)
            return
        }
        if let version = receivedVersion, let current = list.value, current.version < version {
            _ = await list.load(fresh: true) { .failure(APIProblem(.unreachable)) }
        }
        guard let review else { return }
        let reviewInvalid = list.problem != nil || review.version != list.value?.version
            || list.value?.allows(review.change) != true
        if reviewInvalid {
            self.review = nil
            changed = true
        }
    }

    func ask(_ change: PayItemChange) {
        guard canOffer, let snapshot = list.value, let intent = PayItemIntent(snapshot: snapshot, change: change)
        else { return }
        write.clear()
        changed = false
        review = intent
    }

    func cancel() {
        review = nil
    }

    func confirm() async {
        guard !busy, let intent = review, canOffer else { return }
        busy = true
        defer { busy = false }
        await load()
        guard !Task.isCancelled, review == intent, list.problem == nil, let current = list.value,
              current.version == intent.version, current.allows(intent.change) else { return }
        review = nil
        await write.send(intent)
        await settle()
    }

    /// A fresh read verifies this person is still visible. Only the identical unresolved operation is replayed.
    func retry() async {
        guard !busy, let pending = write.unconfirmedDraft, pending.subject == subject else { return }
        busy = true
        defer { busy = false }
        await load()
        guard !Task.isCancelled, list.problem == nil, let current = list.value,
              current.blocked == nil, write.unconfirmedDraft == pending else { return }
        await write.retry()
        await settle()
    }

    private func settle() async {
        let problem = write.problem
        if case let .confirmed(version) = write.phase {
            receivedVersion = version
        }
        if let problem, [.denied, .signedOut, .notFound, .notAvailable, .updateRequired].contains(problem.kind) {
            write.retire()
            review = nil
            receivedVersion = nil
            _ = await list.load(fresh: true) { .failure(problem) }
            context.noteEmployeeProblem(problem)
            return
        }
        if problem?.kind == .conflict {
            changed = true
        }
        await load()
    }
}

enum PayAmountInput {
    /// Payroll stores hundredths even in currencies whose ISO minor unit differs. Don't round what was typed.
    static func minor(_ text: String) -> Int? {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines).reduce(into: "") { result, char in
            if let digit = char.wholeNumberValue, (0 ... 9).contains(digit) {
                result += String(digit)
            } else if char == "٫" || char == "," {
                result.append(".")
            } else {
                result.append(char)
            }
        }
        guard value.range(of: #"^[0-9]{1,8}(\.[0-9]{1,2})?$"#, options: .regularExpression) != nil else { return nil }
        let parts = value.split(separator: ".")
        guard let whole = Int(parts[0]) else { return nil }
        let hundredths = parts.count == 2 ? Int((String(parts[1]) + "0").prefix(2)) ?? 0 : 0
        let total = whole * 100 + hundredths
        return total <= 1_000_000_000 ? total : nil
    }

    static func text(_ minor: Int) -> String {
        "\(minor / 100)." + (minor % 100 < 10 ? "0" : "") + String(minor % 100)
    }
}
