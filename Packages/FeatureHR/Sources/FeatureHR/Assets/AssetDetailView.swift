import CoreNetwork
import DesignSystem
import SwiftUI

/// A change of custody that is asked about before it is sent.
private enum AssetQuestion: String {
    case giveBack = "return"
    case retire, archive
}

struct AssetDetailView: View {
    @State private var model: AssetDetailModel
    let copy: WorkCopy

    @State private var form: AssetFormModel?
    @State private var question: AssetQuestion?
    @State private var showsAssign = false
    @Environment(\.dismiss) private var dismiss

    init(model: AssetDetailModel, copy: WorkCopy) {
        _model = State(initialValue: model)
        self.copy = copy
    }

    var body: some View {
        List {
            OnceWriteNotice(write: model.write, language: copy.language)
            if model.isLoading {
                ProgressView(FiveLocalization.text("common.loading", language: copy.language))
                    .accessibilityIdentifier("live-loading")
            } else if model.isUnconfirmed {
                LiveProblemView(
                    problem: model.problem ?? APIProblem(.unreachable),
                    language: copy.language,
                    retry: model.reload
                )
            } else if model.isGone {
                Text(copy("gone"))
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("asset-gone")
            } else {
                details(model.asset)
                if model.canManage {
                    actions(model.asset)
                }
                AssetCustodyHistorySection(model: model.history, copy: copy, refresh: model.reload)
            }
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .navigationTitle(model.isUnconfirmed ? "" : model.asset.name)
        .task {
            model.openHistory()
            await model.reload()
        }
        .onDisappear { model.closeHistory() }
        .refreshable { await model.reload() }
        .onChange(of: model.isArchived) { _, archived in
            if archived {
                dismiss()
            }
        }
        .sheet(item: $form) { form in
            AssetFormSheet(model: form, copy: copy) { self.form = nil }
        }
        .sheet(isPresented: $showsAssign) {
            AssetAssignSheet(model: model, copy: copy) { showsAssign = false }
        }
        .confirmationDialog(
            question.map { copy("\($0.rawValue).title") } ?? "", isPresented: questionShown,
            titleVisibility: .visible, presenting: question
        ) { asked in
            Button(copy(asked.rawValue), role: .destructive) {
                Task { await answer(asked) }
            }
            .accessibilityIdentifier("asset-\(asked.rawValue)-confirm")
        } message: { asked in
            Text(copy("\(asked.rawValue).body"))
        }
    }

    private var questionShown: Binding<Bool> {
        Binding(get: { question != nil }, set: {
            if !$0 {
                question = nil
            }
        })
    }

    private func answer(_ asked: AssetQuestion) async {
        switch asked {
        case .giveBack: await model.move(.giveBack)
        case .retire: await model.move(.retire)
        case .archive: await model.archive()
        }
    }

    private func details(_ asset: Asset) -> some View {
        Section {
            FiveRecordRow(asset.name, leading: .symbol("shippingbox")) {
                BoardRecordBadge(
                    title: AssetStatusText.name(asset.status, copy),
                    tone: BoardRecordPresentation.assetTone(asset.status)
                )
            }
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("asset-name")
            if asset.holderID != nil {
                LabeledContent(
                    copy("holder"), value: asset.holderID.flatMap { model.names[$0] } ?? copy("holder.unnamed")
                )
            }
            if let day = asset.assignedDay {
                Text(copy("assignedOn", copy.day(day)))
            }
            if let day = asset.returnedDay {
                Text(copy("returnedOn", copy.day(day)))
            }
            line("code", asset.code.map(FiveLocalization.isolateLTR))
            line("category", asset.category)
            line("location", asset.location)
            line("notes", asset.notes)
        }
    }

    @ViewBuilder
    private func line(_ key: String, _ value: String?) -> some View {
        if let value {
            LabeledContent(copy(key), value: value)
        }
    }

    private func actions(_ asset: Asset) -> some View {
        Section {
            // Handing out needs a list of people to choose from.
            if AssetMove.assign(to: asset.id).isAllowed(from: asset.status), !model.names.isEmpty {
                action("assign") {
                    model.write.clear()
                    showsAssign = true
                }
            }
            if AssetMove.giveBack.isAllowed(from: asset.status) {
                action("return") { question = .giveBack }
            }
            if AssetMove.unretire.isAllowed(from: asset.status) {
                action("unretire") { Task { await model.move(.unretire) } }
            }
            action("edit") { form = model.form() }
            if AssetMove.retire.isAllowed(from: asset.status) {
                action("retire") { question = .retire }
            }
            if asset.canArchive {
                action("archive") { question = .archive }
            } else {
                Text(copy("archive.assigned"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func action(_ key: String, _ run: @escaping () -> Void) -> some View {
        Button(copy(key), action: run)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .disabled(model.write.isLocked)
            .accessibilityIdentifier("asset-\(key)")
    }
}
