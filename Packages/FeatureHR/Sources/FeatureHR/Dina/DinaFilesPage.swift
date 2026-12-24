import CoreNetwork
import DesignSystem
import QuickLook
import SwiftUI

struct DinaFilesPage: View {
    @State private var model: DinaFilesModel

    init(context: HRFeatureContext) {
        _model = State(initialValue: DinaFilesModel(context: context))
    }

    private var copy: DinaCopy {
        model.copy
    }

    var body: some View {
        List {
            if let problem = model.openProblem {
                Text(problem.message ?? copy("files.failed"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.destructive)
                    .accessibilityIdentifier("dina-file-failed")
            }
            RecordRows(load: model.files, language: copy.language, retry: model.load) { all in
                if all.isEmpty {
                    Text(copy("files.empty"))
                        .foregroundStyle(Color.five.inkSecondary)
                        .accessibilityIdentifier("dina-files-empty")
                }
                ForEach(all) { row($0) }
            }
        }
        .task { await model.load() }
        .refreshable { await model.load() }
        .quickLookPreview($model.previewURL)
    }

    private func row(_ file: DinaFile) -> some View {
        Button {
            Task { await model.open(file) }
        } label: {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(file.name)
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                Text("\(copy.size(file.byteSize)) · \(copy.instant(file.createdAt))")
                if !file.isReady {
                    Text(copy("files.blocked"))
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
        .disabled(!file.isReady || model.openingID != nil)
        .accessibilityHint(file.isReady ? copy("files.open") : "")
        .accessibilityIdentifier("dina-file-row")
    }
}
