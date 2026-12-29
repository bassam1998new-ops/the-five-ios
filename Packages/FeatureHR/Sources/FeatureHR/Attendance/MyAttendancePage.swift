import CoreNetwork
import DesignSystem
import SwiftUI

struct MyAttendancePage: View {
    @State private var model: MyAttendanceModel
    @State private var showsForm = false
    @State private var openDay: String?

    init(context: HRFeatureContext) {
        _model = State(initialValue: MyAttendanceModel(context: context))
    }

    private var copy: AttendanceCopy {
        AttendanceCopy(language: model.context.language)
    }

    var body: some View {
        List {
            Section {
                FiveButton(copy("request.button"), systemName: "square.and.pencil") { showsForm = true }
                    .accessibilityIdentifier("attendance-request-correction")
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            if model.workday.isAdmitted {
                Section(copy("workday.title")) {
                    EmployeeBoardCard {
                        OwnWorkdayView(model: model.workday, copy: copy)
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            }
            Section(copy("list.title")) {
                RecordRows(load: model.corrections, language: copy.language, retry: model.loadCorrections) { items in
                    if items.isEmpty {
                        FiveEmptyRow(systemName: "clock", text: copy("list.empty"))
                            .accessibilityIdentifier("attendance-corrections-empty")
                    }
                    ForEach(items) { item in
                        CorrectionRow(item: item, copy: copy, proof: model.proof(for: item.id))
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                    }
                }
            }
            if model.showsMonth {
                MonthSections(model: model, copy: copy) { openDay = $0 }
            }
        }
        .fiveBoardList()
        .task { await model.load() }
        .refreshable { await model.load() }
        .sheet(isPresented: $showsForm, onDismiss: model.closeForm) {
            CorrectionSheet(model: model, copy: copy) { showsForm = false }
                .environment(\.layoutDirection, copy.language.layoutDirection)
        }
        .navigationDestination(item: $openDay) { day in
            MyAttendanceDayView(model: model, day: day, copy: copy)
        }
    }
}

struct CorrectionRow: View {
    let item: AttendanceCorrection
    let copy: AttendanceCopy
    let proof: CorrectionProofModel

    var body: some View {
        EmployeeBoardCard(accent: item.status == .rejected ? Color.five.destructive : nil) {
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .top, spacing: CGFloat.five.space8) {
                        kind
                        Spacer(minLength: CGFloat.five.space4)
                        status
                    }
                    VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                        kind
                        status
                    }
                }
                Text("\(copy.day(item.day)) · \(copy.wallClock(item.time))")
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                Text(item.reason)
                    .font(Font.five.body)
                    .foregroundStyle(Color.five.ink)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("attendance-correction-row")
            if let evidence = item.evidence {
                Divider()
                CorrectionProofView(item: item, evidence: evidence, model: proof, copy: copy)
            }
            if let decision = item.decisionNote, !decision.isEmpty {
                Divider()
                note(copy("note.title"), decision)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var kind: some View {
        Text(copy.kind(item.kind))
            .font(Font.five.cardTitle)
            .foregroundStyle(Color.five.ink)
    }

    private var status: some View {
        FiveStatusBadge(kind: badge, label: copy("status.\(item.status.rawValue)"))
    }

    private var badge: FiveStatusKind {
        switch item.status {
        case .pending: .pending
        case .approved: .approved
        case .rejected: .rejected
        }
    }

    private func note(_ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: CGFloat.five.space8) {
            Image(systemName: "text.bubble")
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(title)
                    .font(Font.five.secondary.weight(.semibold))
                    .foregroundStyle(Color.five.inkSecondary)
                Text(text)
                    .font(Font.five.body)
                    .foregroundStyle(Color.five.ink)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}
