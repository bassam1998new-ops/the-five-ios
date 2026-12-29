import CoreNetwork
import DesignSystem
import QuickLook
import SwiftUI

struct DinaFilesPage: View {
    @State private var model: DinaFilesModel
    @Environment(\.scenePhase) private var scenePhase

    init(model: DinaFilesModel) {
        _model = State(initialValue: model)
    }

    private var copy: DinaCopy {
        model.copy
    }

    var body: some View {
        List {
            Section {
                DinaSearchField(text: $model.query, prompt: copy("files.search"))
                    .accessibilityIdentifier("dina-files-search")
                Text(copy("files.attachmentNote"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
            filters
            if let problem = model.openProblem {
                Text(problem.message ?? copy("files.failed"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.destructive)
                    .accessibilityIdentifier("dina-file-failed")
            }
            RecordRows(load: model.files, language: copy.language, retry: model.load) { all in
                if let problem = model.files.problem, LiveCopy.canRetry(problem) {
                    Button(LiveCopy.retry(copy.language)) { Task { await model.load() } }
                        .accessibilityIdentifier("live-retry")
                }
                let visible = model.visible(all)
                if all.isEmpty {
                    FiveEmptyRow(systemName: "doc", text: copy("files.empty"))
                        .accessibilityIdentifier("dina-files-empty")
                } else if visible.isEmpty {
                    FiveEmptyRow(systemName: "magnifyingglass", text: copy("files.filteredEmpty"))
                        .accessibilityIdentifier("dina-files-filtered-empty")
                }
                ForEach(visible) { row($0) }
                if all.count == 100 { Text(copy("files.bound")).font(Font.five.secondary) }
            }
        }
        .fiveInsetGroupedListStyle()
        .scrollDismissesKeyboard(.interactively)
        .task { await model.load() }
        .refreshable { await model.load() }
        .quickLookPreview($model.previewURL)
        .onChange(of: scenePhase) {
            if scenePhase == .background { model.closePreview() }
        }
    }

    private var filters: some View {
        Section {
            Picker(copy("files.filter"), selection: $model.kind) {
                Text(copy("files.kind.all")).tag(DinaFile.Kind?.none)
                ForEach(DinaFile.Kind.allCases, id: \.self) { kind in
                    Text(copy("files.kind.\(kind.rawValue)")).tag(DinaFile.Kind?.some(kind))
                }
            }
            .accessibilityIdentifier("dina-files-kind")
            Picker(copy("files.order"), selection: $model.order) {
                ForEach(DinaFilesModel.Order.allCases, id: \.self) { order in
                    Text(copy("files.order.\(order.rawValue)")).tag(order)
                }
            }
            .accessibilityIdentifier("dina-files-sort")
            if model.hasFilter {
                Button(copy("files.clearFilter")) { model.clearFilter() }
                    .accessibilityIdentifier("dina-files-clear")
            }
        }
    }

    private func symbol(_ kind: DinaFile.Kind) -> String {
        switch kind {
        case .document: "doc.text"
        case .spreadsheet: "tablecells"
        case .image: "photo"
        case .audio: "waveform"
        case .video: "film"
        case .other: "doc"
        }
    }

    private func row(_ file: DinaFile) -> some View {
        Button {
            Task { await model.open(file) }
        } label: {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Label(file.name, systemImage: symbol(file.kind))
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                Text(copy("files.kind.\(file.kind.rawValue)"))
                Text("\(copy.size(file.byteSize)) · \(copy.instant(file.createdAt))")
                if !file.isReady {
                    Text(copy("files.blocked"))
                } else if !file.canPreview {
                    Text(copy("files.previewUnsupported"))
                }
                if model.openingID == file.id {
                    ProgressView(copy("files.opening"))
                }
            }
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.inkSecondary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
        }
        .disabled(!model.canOpen(file))
        .accessibilityHint(model.canOpen(file) ? copy("files.open") : "")
        .accessibilityIdentifier("dina-file-row")
    }
}
