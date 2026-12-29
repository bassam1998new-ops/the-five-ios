import CoreNetwork
import DesignSystem
import SwiftUI

/// Access requests waiting for this person, to approve or decline.
struct AccessWaitingPage: View {
    @State private var model: AccessWaitingModel

    init(context: HRFeatureContext) {
        _model = State(initialValue: AccessWaitingModel(context: context))
    }

    private var copy: AccessCopy {
        AccessCopy(language: model.context.language)
    }

    var body: some View {
        List {
            if let notice = model.notice {
                Label(
                    copy.text(notice == .approved ? "waiting.approved" : "waiting.declined"),
                    systemImage: "checkmark.circle"
                )
                .accessibilityIdentifier("access-waiting-notice")
            }
            RecordRows(load: model.waiting, language: copy.language, retry: model.load) { requests in
                if requests.isEmpty {
                    EmployeeNote(text: copy.text("waiting.empty"))
                        .accessibilityIdentifier("access-waiting-empty")
                }
                ForEach(requests) { request in
                    AccessWaitingRow(model: model, request: request)
                }
            }
        }
        .fiveBoardList()
        .navigationTitle(copy.text("waiting.title"))
        .task { await model.load() }
        .refreshable { await model.load() }
    }
}
