import CoreNetwork
import DesignSystem
import SwiftUI

/// Adds a file to the record on screen, for someone who looks after everyone's documents.
struct PersonDocumentUpload: View {
    let model: PersonModel
    let person: PersonRecord
    var uploaded: () async -> Void = {}
    @State private var isShown = false

    private var copy: DocumentsCopy {
        DocumentsCopy(language: model.context.language)
    }

    var body: some View {
        FiveButton(copy("upload.button"), role: .secondary) {
            model.beginDocumentUpload()
            isShown = model.documentUpload != nil
        }
        .accessibilityIdentifier("person-upload-document")
        .sheet(isPresented: $isShown, onDismiss: model.endDocumentUpload) {
            if let upload = model.documentUpload {
                DocumentUploadSheet(
                    model: upload, copy: copy, personName: person.name, uploaded: uploaded, close: { isShown = false }
                )
                .environment(\.layoutDirection, copy.language.layoutDirection)
            }
        }
    }
}
