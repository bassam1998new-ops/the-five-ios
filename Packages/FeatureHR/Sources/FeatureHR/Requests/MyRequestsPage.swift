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
    @Environment(\.scenePhase) private var scenePhase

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
                LiveWriteNotice(model.cancel, language: copy.language) { _ in
                    Task { await model.cancellationFinished() }
                }
            }
            Section(copy("details.title")) {
                RecordRows(load: model.details, language: copy.language, retry: model.loadDetails) { items in
                    if items.isEmpty {
                        empty("requests-details-empty")
                    }
                    ForEach(items) { item in
                        DetailsRequestRow(item: item, copy: copy, isBusy: model.cancellationLocked) {
                            await model.cancel(item)
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                }
            }
            Section(copy("service.title")) {
                RecordRows(load: model.services, language: copy.language, retry: model.loadServices) { items in
                    if items.isEmpty {
                        empty("requests-service-empty")
                    }
                    ForEach(items) { item in
                        ServiceRequestRow(
                            item: item, copy: copy, isBusy: model.cancellationLocked, preview: model.proof,
                            access: model.proofAccess(item), stillCurrent: { model.canOpenProof(item) },
                            cancel: { await model.cancel(item) }
                        )
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                    }
                }
            }
        }
        .fiveBoardList()
        .quickLookPreview(Bindable(model.proof).url)
        .task { await model.load() }
        .refreshable { await model.load() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .background { model.background() }
        }
        .task(id: scenePhase == .active) {
            if scenePhase == .active { await model.activate() }
        }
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
        FiveButton(copy(key), role: .secondary, systemName: symbol, action: action)
            .accessibilityIdentifier(identifier)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    private func empty(_ identifier: String) -> some View {
        FiveEmptyRow(systemName: "paperplane", text: copy("empty"))
            .accessibilityIdentifier(identifier)
    }
}
