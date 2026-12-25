import CoreNetwork
import DesignSystem
import QuickLook
import SwiftUI

struct MyRequestsPage: View {
    private enum Form: Identifiable {
        case details, service

        var id: Self {
            self
        }
    }

    @State private var model: MyRequestsModel
    @State private var open: Form?

    init(context: HRFeatureContext) {
        _model = State(initialValue: MyRequestsModel(context: context))
    }

    private var copy: WorkCopy {
        WorkCopy(language: model.context.language, table: "Requests")
    }

    var body: some View {
        List {
            Section {
                ask("details.ask", "square.and.pencil", identifier: "requests-ask-details") {
                    model.detailsForm.compose()
                    open = .details
                }
                // The proof a transport or accommodation request needs goes through uploads.
                if model.context.has(.uploads) {
                    ask("service.ask", "car", identifier: "requests-ask-service") {
                        model.serviceForm.compose()
                        open = .service
                    }
                }
                OnceWriteNotice(write: model.cancel, language: copy.language)
            }
            Section(copy("details.title")) {
                RecordRows(load: model.details, language: copy.language, retry: model.loadDetails) { items in
                    if items.isEmpty {
                        empty("requests-details-empty")
                    }
                    ForEach(items) { item in
                        DetailsRequestRow(item: item, copy: copy, isBusy: model.cancel.isSending) {
                            await model.cancel(item)
                        }
                    }
                }
            }
            Section(copy("service.title")) {
                RecordRows(load: model.services, language: copy.language, retry: model.loadServices) { items in
                    if items.isEmpty {
                        empty("requests-service-empty")
                    }
                    ForEach(items) { item in
                        let busy = model.cancel.isSending
                        ServiceRequestRow(item: item, copy: copy, isBusy: busy, preview: model.proof) {
                            await model.cancel(item)
                        }
                    }
                }
            }
        }
        .quickLookPreview(Bindable(model.proof).url)
        .task { await model.load() }
        .refreshable { await model.load() }
        .sheet(item: $open) { form in
            Group {
                switch form {
                case .details:
                    DetailsRequestSheet(
                        model: model.detailsForm, copy: copy, sent: model.loadDetails, close: { open = nil }
                    )
                case .service:
                    ServiceRequestSheet(
                        model: model.serviceForm, copy: copy, sent: model.loadServices, close: { open = nil }
                    )
                }
            }
            .environment(\.layoutDirection, copy.language.layoutDirection)
        }
    }

    private func ask(_ key: String, _ symbol: String, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(copy(key), systemImage: symbol)
                .frame(minHeight: CGFloat.five.minTapTarget)
        }
        .accessibilityIdentifier(identifier)
    }

    private func empty(_ identifier: String) -> some View {
        Text(copy("empty"))
            .foregroundStyle(Color.five.inkSecondary)
            .accessibilityIdentifier(identifier)
    }
}
