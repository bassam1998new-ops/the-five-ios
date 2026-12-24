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
                Button {
                    showsForm = true
                } label: {
                    Label(copy("request.button"), systemImage: "square.and.pencil")
                        .frame(minHeight: CGFloat.five.minTapTarget)
                }
                .accessibilityIdentifier("attendance-request-correction")
            }
            Section(copy("list.title")) {
                RecordRows(load: model.corrections, language: copy.language, retry: model.loadCorrections) { items in
                    if items.isEmpty {
                        Text(copy("list.empty"))
                            .foregroundStyle(Color.five.inkSecondary)
                            .accessibilityIdentifier("attendance-corrections-empty")
                    }
                    ForEach(items) { CorrectionRow(item: $0, copy: copy) }
                }
            }
            if model.showsMonth {
                MonthSections(model: model, copy: copy) { openDay = $0 }
            }
        }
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

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text("\(copy.kind(item.kind)) · \(copy.day(item.day)) · \(copy.wallClock(item.time))")
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                Text(item.reason)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                FiveStatusBadge(kind: badge, label: copy("status.\(item.status.rawValue)"))
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("attendance-correction-row")
            if let question = item.question {
                note(copy("question.title"), question)
                if let website = URL(string: "https://thefive.space") {
                    Link(copy("question.web"), destination: website)
                        .frame(minHeight: CGFloat.five.minTapTarget)
                        .accessibilityIdentifier("attendance-question-website")
                }
            }
            if let decision = item.decisionNote, !decision.isEmpty {
                note(copy("note.title"), decision)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(.vertical, CGFloat.five.space4)
    }

    private var badge: FiveStatusKind {
        switch item.status {
        case .pending: .pending
        case .approved: .approved
        case .rejected: .rejected
        }
    }

    private func note(_ title: String, _ text: String) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(title)
                .font(Font.five.secondary.weight(.semibold))
            Text(text)
                .font(Font.five.secondary)
        }
        .foregroundStyle(Color.five.ink)
        .accessibilityElement(children: .combine)
    }
}
