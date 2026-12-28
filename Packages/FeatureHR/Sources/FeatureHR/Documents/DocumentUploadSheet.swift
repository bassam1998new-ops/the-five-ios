import CoreNetwork
import DesignSystem
import SwiftUI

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
            styledForm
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
        .filePicker(isPresented: $picks, accepted: model.accepted, chosen: model.choose)
    }

    @ViewBuilder
    private var styledForm: some View {
        if model.context.space == .employee, personName == nil {
            uploadForm.fiveBoardList()
        } else {
            uploadForm
        }
    }

    private var uploadForm: some View {
        Form {
            if !model.isOwnUploadAdmitted {
                EmployeeNote(text: LiveCopy.title(APIProblem(.denied), language: copy.language))
            } else if model.write.isSaved {
                receipt
            } else if model.isAdmitted {
                fields
                actions
            } else {
                Section {
                    if model.write.unconfirmedDraft != nil || model.write.isSending {
                        Text(LiveCopy.text("live.unconfirmed.title", copy.language))
                            .accessibilityIdentifier("write-unconfirmed")
                    } else {
                        Text(LiveCopy.title(APIProblem(.denied), language: copy.language))
                    }
                }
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
            Toggle(copy("upload.hasExpiry"), isOn: $model.hasExpiry)
                .accessibilityIdentifier("documents-upload-has-expiry")
            if model.hasExpiry {
                WorkDatePicker(
                    label: copy("upload.expiry"), date: $model.expiry, language: copy.language,
                    identifier: "documents-upload-expiry"
                )
            }
            Button {
                guard model.isOwnUploadAdmitted else { return }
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
            Text(sized(model.hintKey))
        }
        .disabled(model.isBusy || model.write.unconfirmedDraft != nil)
    }

    private var actions: some View {
        Section {
            if let rejection = model.rejection {
                problemText(sized(rejection))
            }
            if let problem = model.uploadProblem {
                problemText(problem.message ?? copy("upload.failed"))
            }
            LiveWriteNotice(model.write, language: copy.language) { _ in
                Task { if model.isAdmitted { await uploaded() } }
            }
            if model.write.unconfirmedDraft == nil {
                if model.context.space == .employee, personName == nil {
                    FiveButton(
                        model.isBusy ? copy("upload.busy") : copy("upload.submit"),
                        isDisabled: model.isBusy || model.file == nil, systemName: "arrow.up.doc",
                        action: submit
                    )
                    .accessibilityIdentifier("documents-upload-submit")
                } else {
                    Button(model.isBusy ? copy("upload.busy") : copy("upload.submit"), action: submit)
                        .font(Font.five.button)
                        .frame(minHeight: CGFloat.five.minTapTarget)
                        .disabled(model.isBusy || model.file == nil)
                        .accessibilityIdentifier("documents-upload-submit")
                }
            }
        }
    }

    private func submit() {
        Task {
            if await model.submit(), model.isAdmitted { await uploaded() }
        }
    }

    /// The words about a file, with the largest size this upload may have.
    private func sized(_ key: String) -> String {
        copy(key).replacingOccurrences(of: "%@", with: "\(model.sizeLimitMegabytes)")
    }

    private func problemText(_ text: String) -> some View {
        Text(text)
            .font(Font.five.secondary)
            .foregroundStyle(Color.five.destructive)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("documents-upload-problem")
    }
}
