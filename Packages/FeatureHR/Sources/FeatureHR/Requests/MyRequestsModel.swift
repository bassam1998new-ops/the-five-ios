import CoreNetwork
import Foundation
import Observation

/// What the person has asked People HR for, with the two forms that ask.
@MainActor
@Observable
final class MyRequestsModel {
    let context: HRFeatureContext
    let details = LiveLoad<[DetailsRequest]>()
    let services = LiveLoad<[ServiceRequest]>()
    let cancel = OnceWrite()
    let proof: RemoteFilePreview
    let detailsForm: DetailsRequestModel
    let serviceForm: ServiceRequestModel

    init(context: HRFeatureContext) {
        self.context = context
        detailsForm = DetailsRequestModel(context: context)
        serviceForm = ServiceRequestModel(context: context)
        proof = RemoteFilePreview(api: context.api, scope: context.scope, report: context.report)
    }

    func load() async {
        await loadDetails()
        await loadServices()
    }

    func loadDetails() async {
        await context.noteEmployeeProblem(
            details.load { [context] in await context.api.detailsRequests(context.scope) }
        )
    }

    func loadServices() async {
        await context.noteEmployeeProblem(
            services.load { [context] in await context.api.serviceRequests(context.scope) }
        )
    }

    func cancel(_ request: DetailsRequest) async {
        await cancel.run(context, reload: loadDetails) { [context] in
            await context.api.cancelDetailsRequest(context.scope, id: request.id)
        }
    }

    func cancel(_ request: ServiceRequest) async {
        await cancel.run(context, reload: loadServices) { [context] in
            await context.api.cancelServiceRequest(context.scope, id: request.id)
        }
    }
}
