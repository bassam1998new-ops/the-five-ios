import CoreNetwork
import DesignSystem
import Foundation
import SwiftUI

/// Exact returned-row categories. The API's pending count also includes unrecognized statuses.
enum PayrollDeliveryFilter: String, CaseIterable, Hashable {
    case all, sent, failed, pending, unknown

    func matches(_ status: PayrollDeliveryStatus) -> Bool {
        switch self {
        case .all: true
        case .sent: [.sent, .delivered].contains(status)
        case .failed: [.failed, .bounced].contains(status)
        case .pending: status == .pending
        case .unknown: status == .other
        }
    }
}

/// The independent run response has all line IDs; the delivery endpoint can cap its answer.
/// Only match the two reads on the same run, period, line and employee IDs.
struct PayrollDeliveryTriage {
    let items: [PayrollDelivery.Item]
    let runPeople: Int

    init?(run: PayrollRunDetail, delivery: PayrollDelivery) {
        guard run.id == delivery.runID, run.period == delivery.period,
              run.people == run.lines.count, delivery.total == delivery.items.count,
              delivery.items.count <= run.lines.count else { return nil }
        let lines = Dictionary(grouping: run.lines, by: \.id)
        guard lines.count == run.lines.count,
              delivery.items.allSatisfy({ row in lines[row.id]?.first?.employeeID == row.employeeID }),
              Set(delivery.items.map(\.id)).count == delivery.items.count else { return nil }
        items = delivery.items
        runPeople = run.people
    }

    var isPartial: Bool { items.count != runPeople }

    func count(_ filter: PayrollDeliveryFilter) -> Int {
        items.count { filter.matches($0.status) }
    }

    func rows(filter: PayrollDeliveryFilter, search: String) -> [PayrollDelivery.Item] {
        let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return items.filter {
            filter.matches($0.status) && (query.isEmpty || $0.name?.localizedStandardContains(query) == true)
        }
    }
}

extension PayrollRunModel {
    var currentDeliveryTriage: PayrollDeliveryTriage? {
        guard admitted, detail.problem == nil, delivery.problem == nil, !detail.isLoading, !delivery.isLoading,
              let run = detail.value, let value = delivery.value else { return nil }
        return PayrollDeliveryTriage(run: run, delivery: value)
    }
}

struct PayrollDeliveryCopy {
    let language: FiveAppLanguage
    var payroll: PayrollCopy { PayrollCopy(language: language) }

    func callAsFunction(_ key: String) -> String {
        FiveFeatureLocalization.text(key, language: language, table: "PayrollDelivery")
    }

    func pair(_ key: String, _ first: Int, _ second: Int) -> String {
        String(format: callAsFunction(key), payroll.number(first), payroll.number(second))
    }

    func status(_ status: PayrollDeliveryStatus) -> String {
        switch status {
        case .pending: callAsFunction("status.pending")
        case .other: callAsFunction("status.unknown")
        default: payroll.delivery(status)
        }
    }
}

struct PayrollDeliveryCounts: View {
    let snapshot: PayrollDeliveryTriage
    let copy: PayrollDeliveryCopy

    var body: some View {
        FinanceFact(label: copy("covered"), value: copy.pair("pair", snapshot.items.count, snapshot.runPeople))
            .accessibilityIdentifier("payroll-delivery-coverage")
        if snapshot.isPartial {
            EmployeeNote(text: copy("partial"))
                .accessibilityIdentifier("payroll-delivery-partial")
        }
        ForEach([PayrollDeliveryFilter.sent, .failed, .pending, .unknown], id: \.self) { filter in
            FinanceFact(label: copy("filter." + filter.rawValue), value: copy.payroll.number(snapshot.count(filter)))
        }
    }
}

struct PayrollDeliveryTriagePage: View {
    let model: PayrollRunModel
    @State private var search = ""
    @State private var filter = PayrollDeliveryFilter.all
    @State private var refreshing = false
    @State private var finished = false

    private var copy: PayrollDeliveryCopy { PayrollDeliveryCopy(language: model.context.language) }

    var body: some View {
        List {
            if !finished || refreshing {
                ProgressView().accessibilityIdentifier("payroll-delivery-loading")
            } else if let snapshot = model.currentDeliveryTriage {
                summary(snapshot)
                rows(snapshot)
            } else if let problem = model.delivery.problem ?? model.detail.problem {
                LiveProblemView(problem: problem, language: copy.language, retry: { await reload() })
            } else {
                EmployeeNote(text: copy("unverified"))
                Button(copy("refresh")) { Task { await reload() } }
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .navigationTitle(copy.payroll("delivery.title"))
        .searchable(text: $search, prompt: copy("search"))
        .task { await reload() }
        .refreshable { await reload() }
        .accessibilityIdentifier("payroll-delivery-triage")
    }

    private func reload() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false; finished = true }
        await model.refreshDelivery()
    }

    private func summary(_ snapshot: PayrollDeliveryTriage) -> some View {
        Section {
            PayrollDeliveryCounts(snapshot: snapshot, copy: copy)
        } footer: {
            Text(copy("meaning"))
        }
    }

    private func rows(_ snapshot: PayrollDeliveryTriage) -> some View {
        let shown = snapshot.rows(filter: filter, search: search)
        return Section {
            Picker(copy("filter"), selection: $filter) {
                ForEach(PayrollDeliveryFilter.allCases, id: \.self) { option in
                    Text(copy("filter." + option.rawValue)).tag(option)
                }
            }.accessibilityIdentifier("payroll-delivery-filter")
            FinanceFact(label: copy("matching"), value: copy.payroll.number(shown.count))
            if snapshot.items.isEmpty {
                EmployeeNote(text: copy("empty"))
            } else if shown.isEmpty {
                EmployeeNote(text: copy("noMatch"))
            } else {
                ForEach(shown) { item in row(item) }
            }
        } footer: {
            Text(copy("readonly"))
        }
    }

    private func row(_ item: PayrollDelivery.Item) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(item.name ?? copy.payroll("name.unknown"))
                .font(Font.five.rowTitle)
                .foregroundStyle(Color.five.ink)
            FiveStatusBadge(kind: badge(item.status), label: copy.status(item.status))
            FinanceFact(
                label: copy("emailTimestamp"),
                value: item.sentAt.map(copy.payroll.instant) ?? copy("notRecorded")
            )
        }
        .privacySensitive()
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("payroll-delivery-recipient")
    }

    private func badge(_ status: PayrollDeliveryStatus) -> FiveStatusKind {
        switch status {
        case .delivered: .approved
        case .failed, .bounced: .rejected
        case .sent, .pending: .pending
        case .other: .draft
        }
    }
}
