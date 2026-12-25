import CoreNetwork
import DesignSystem
import SwiftUI
#if canImport(UniformTypeIdentifiers)
import UniformTypeIdentifiers
#endif

struct DocumentUploadSheet: View {
    @Bindable var model: DocumentUploadModel
    let copy: DocumentsCopy
    /// Set when the file goes on someone else's record.
    var personName: String?
    let uploaded: () async -> Void
    let close: () -> Void
    @State private var picks = false

    var body: some View {
        NavigationStack {
            Form {
                if model.write.isSaved {
                    receipt
                } else {
                    fields
                    actions
                }
            }
            .navigationTitle(copy("upload.button"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("upload.close"), action: close)
                        .disabled(model.isBusy)
                        .accessibilityIdentifier("documents-upload-close")
                }
            }
        }
        .interactiveDismissDisabled(model.isBusy)
        .fileImporter(isPresented: $picks, allowedContentTypes: [.pdf, .jpeg, .png, .webP]) { result in
            if case let .success(url) = result {
                model.choose(url)
            }
        }
    }

    private var receipt: some View {
        Section {
            Label(copy("upload.done"), systemImage: "checkmark.circle")
                .font(Font.five.headline)
                .accessibilityIdentifier("documents-uploaded")
        }
    }

    private var fields: some View {
        Section {
            Picker(selection: $model.kind) {
                ForEach(model.kinds, id: \.self) { Text(copy.kind($0)).tag($0) }
            } label: {
                Text(copy("filter.type"))
            }
            .accessibilityIdentifier("documents-upload-type")
            TextField(copy("upload.name"), text: $model.title)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("documents-upload-name")
            Button {
                picks = true
            } label: {
                Label(model.file?.name ?? copy("upload.choose"), systemImage: "paperclip")
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
            .accessibilityIdentifier("documents-upload-choose")
        } header: {
            if let personName {
                Text(copy("upload.for").replacingOccurrences(of: "%@", with: personName))
                    .textCase(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("documents-upload-for")
            }
        } footer: {
            Text(copy("upload.hint"))
        }
        .disabled(model.isBusy || model.write.unconfirmedDraft != nil)
    }

    private var actions: some View {
        Section {
            if let rejection = model.rejection {
                problemText(copy(rejection))
            }
            if let problem = model.uploadProblem {
                problemText(problem.message ?? copy("upload.failed"))
            }
            LiveWriteNotice(model.write, language: copy.language) { _ in
                Task { await uploaded() }
            }
            if model.write.unconfirmedDraft == nil {
                Button(model.isBusy ? copy("upload.busy") : copy("upload.submit")) {
                    Task {
                        if await model.submit() {
                            await uploaded()
                        }
                    }
                }
                .font(Font.five.button)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .disabled(model.isBusy || model.file == nil)
                .accessibilityIdentifier("documents-upload-submit")
            }
        }
    }

    private func problemText(_ text: String) -> some View {
        Text(text)
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.destructive)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("documents-upload-problem")
    }
}
