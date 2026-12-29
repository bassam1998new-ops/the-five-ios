import CoreNetwork
import DesignSystem
import SwiftUI

/// What happened to the last calculation or reopening, and the check after a lost answer.
struct PayrollChangeNotice: View {
    let model: PayrollRunModel
    let copy: PayrollCopy

    private var kind: String {
        model.changeKind.rawValue
    }

    var body: some View {
        switch model.change.phase {
        case .idle, .sending:
            if model.isChangeFound {
                observedResult
            }
        case .confirmed, .savedEarlier:
            observedResult
        case let .refused(problem):
            PayrollRefusal(problem: problem, copy: copy)
        case .unconfirmed:
            unconfirmed
        }
    }

    @ViewBuilder
    private var observedResult: some View {
        if model.changeKind != .calculate || model.calculationResultIsCurrent {
            done
        } else {
            // An old saved action is not evidence that today's inputs are calculated.
            Button(copy("calculate.check")) {
                Task { await model.load() }
            }
            .disabled(model.isBusy)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier("payroll-change-check")
        }
    }

    private var done: some View {
        Text(copy("\(kind).done"))
            .font(Font.five.headline)
            .foregroundStyle(Color.five.ink)
            .accessibilityIdentifier("payroll-change-done")
    }

    private var unconfirmed: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            EmployeeNote(text: copy("\(kind).\(model.isChangeMissing ? "unchanged" : "unconfirmed")"))
                .accessibilityIdentifier("payroll-change-unconfirmed")
            Button(copy("\(kind).\(model.isChangeMissing ? "again" : "check")")) {
                Task {
                    if model.isChangeMissing {
                        await model.sendChangeAgain()
                    } else {
                        await model.checkChange()
                    }
                }
            }
            .disabled(model.isBusy)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier("payroll-change-check")
        }
    }
}

/// The server's sentence is not translated, so the app's own line comes first.
struct PayrollRefusal: View {
    let problem: APIProblem
    let copy: PayrollCopy

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Label(copy("notice.refused"), systemImage: "exclamationmark.triangle")
                .font(Font.five.headline)
            Text(problem.message ?? LiveCopy.title(problem, language: copy.language))
                .font(Font.five.secondary)
        }
        .foregroundStyle(Color.five.destructive)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("write-refused")
    }
}
