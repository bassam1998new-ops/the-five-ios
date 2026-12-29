import CoreNetwork
import DesignSystem
import SwiftUI
import UniformTypeIdentifiers

struct CandidateCVSection: View {
    @Bindable var model: CandidateCVModel
    let language: FiveAppLanguage
    @State private var picking = false
    @State private var confirming = false

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    private var types: [UTType] {
        [.pdf] + (UTType(filenameExtension: "docx").map { [$0] } ?? [])
    }

    var body: some View {
        Section(copy("cv.title")) {
            if model.rights.isLoading || model.isBusy {
                ProgressView(copy("cv.working"))
            }
            if model.rights.problem != nil {
                HiringNote(copy("cv.rightsFailed"))
            }
            if model.rights.problem != nil || model.needsRightsRefresh {
                Button(copy("recheck.action")) { Task { await model.activate() } }
                    .disabled(model.isBusy)
                    .accessibilityIdentifier("candidate-cv-rights-retry")
            }
            if model.canOpen {
                Button {
                    Task { await model.open() }
                } label: {
                    Label(copy("cv.open"), systemImage: "doc.text.magnifyingglass")
                        .frame(minHeight: CGFloat.five.minTapTarget)
                }
                .disabled(model.isBusy)
                .accessibilityIdentifier("candidate-cv-open")
            }
            if model.canChoose {
                Button {
                    picking = true
                } label: {
                    Label(copy("cv.pick"), systemImage: "arrow.up.doc")
                        .frame(minHeight: CGFloat.five.minTapTarget)
                }
                .accessibilityIdentifier("candidate-cv-pick")
                .fileImporter(isPresented: $picking, allowedContentTypes: types) { result in
                    if case let .success(url) = result { model.choose(url) }
                }
                HiringNote(copy("cv.hint"))
            }
            if let file = model.file {
                HiringFact(copy("cv.selected"), file.name)
                if model.canUpload, !model.isBusy, model.write.unconfirmedDraft == nil {
                    FiveButton(copy("cv.upload")) { confirming = true }
                        .accessibilityIdentifier("candidate-cv-upload")
                        .confirmationDialog(copy("cv.confirm"), isPresented: $confirming, titleVisibility: .visible) {
                            Button(copy("cv.upload")) { Task { await model.upload() } }
                            Button(copy("action.cancel"), role: .cancel) {}
                        }
                    Button(copy("action.cancel"), action: model.cancelSelection)
                        .accessibilityIdentifier("candidate-cv-cancel")
                }
            }
            if model.canUpload, !model.isBusy, model.write.unconfirmedDraft != nil {
                HiringNote(copy("cv.unconfirmed"))
                FiveButton(copy("recheck.action")) { Task { await model.upload() } }
                    .accessibilityIdentifier("candidate-cv-retry")
            }
            HiringFieldError(text: model.validation.map { copy($0) })
            if let problem = model.problem, model.rights.problem == nil {
                HiringFieldError(text: problem.message ?? copy("cv.failed"))
            }
            if model.attached {
                Label(
                    copy(model.checkedAfterAttach ? "cv.saved" : "cv.savedUnchecked"), systemImage: "checkmark.circle"
                )
                .accessibilityIdentifier("candidate-cv-result")
            } else if model.write.isSaved {
                HiringNote(copy("cv.savedEarlier"))
            }
            if !model.canOpen, !model.canUpload, model.rights.value != nil {
                HiringNote(copy("cv.noActions"))
            }
        }
    }
}
