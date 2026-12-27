import CoreNetwork
import Foundation
import Observation

enum OwnRequestCancellation: Sendable, Equatable {
    case details(UUID)
    case service(UUID)
}

/// Exact personal requests, with a stable original key for an uncertain withdrawal.
@MainActor
@Observable
final class MyRequestsModel {
    let context: HRFeatureContext
    private(set) var details = LiveLoad<[DetailsRequest]>()
    private(set) var services = LiveLoad<[ServiceRequest]>()
    let cancel: SafeWrite<OwnRequestCancellation, UUID>
    let proof: RemoteFilePreview
    let detailsForm: DetailsRequestModel
    let serviceForm: ServiceRequestModel
    private var isBackgrounded = false

    init(context: HRFeatureContext) {
        self.context = context
        detailsForm = DetailsRequestModel(context: context)
        serviceForm = ServiceRequestModel(context: context)
        proof = RemoteFilePreview(api: context.api, scope: context.scope, report: context.report)
        let api = context.ownAPI(.requests)
        cancel = SafeWrite.readingFirst(
            landed: { item in await Self.readWithdrawal(item, context: context, api: api) },
            send: { item, key in
                switch item {
                case let .details(id): await api.cancelDetailsRequest(context.scope, key: key, id: id)
                case let .service(id): await api.cancelServiceRequest(context.scope, key: key, id: id)
                }
            }
        )
        _ = context.onRetirement { [weak self] in self?.retire() }
    }

    var isAdmitted: Bool { context.admitsOwn(.requests) }
    var cancellationLocked: Bool { cancel.isSending || cancel.unconfirmedDraft != nil }

    private func retire() {
        details = LiveLoad()
        services = LiveLoad()
        proof.invalidateScoped()
        cancel.retire()
    }

    func background() {
        isBackgrounded = true
        proof.invalidateScoped()
    }

    func activate() async {
        guard isBackgrounded, isAdmitted else { return }
        isBackgrounded = false
        await load()
    }

    func load() async {
        await loadDetails()
        await loadServices()
    }

    func loadDetails() async {
        guard isAdmitted else { return }
        let load = details
        let api = context.ownAPI(.requests)
        let problem = await load.load { await Self.readDetails(context, api: api) }
        if isAdmitted, details === load { context.noteEmployeeProblem(problem) }
    }

    func loadServices() async {
        guard isAdmitted else { return }
        // The same ID can now carry a different proof or no proof. Keep no old copy or flight
        // while its owning list is refreshed; a current row can be opened explicitly again.
        proof.invalidateScoped()
        let load = services
        let api = context.ownAPI(.requests)
        let problem = await load.load { await Self.readServices(context, api: api) }
        guard isAdmitted, services === load else { return }
        context.noteEmployeeProblem(problem)
    }

    func canOpenProof(_ item: ServiceRequest) -> Bool {
        isAdmitted && !isBackgrounded && services.problem == nil && !services.isLoading
            && item.proofName != nil && services.value?.contains(item) == true
    }

    func proofAccess(_ item: ServiceRequest) -> LiveAPI {
        context.ownAPI(.requests) { [weak self] in self?.canOpenProof(item) == true }
    }

    func cancel(_ request: DetailsRequest) async {
        guard isAdmitted, !cancellationLocked, details.problem == nil, !details.isLoading,
              request.canCancel, request.status == .pending, details.value?.contains(request) == true else { return }
        await cancel.send(.details(request.id))
        await cancellationFinished()
    }

    func cancel(_ request: ServiceRequest) async {
        guard isAdmitted, !cancellationLocked, services.problem == nil, !services.isLoading,
              request.canCancel, request.status == .pending, services.value?.contains(request) == true else { return }
        await cancel.send(.service(request.id))
        await cancellationFinished()
    }

    func cancellationFinished() async {
        guard isAdmitted else { return }
        context.noteEmployeeProblem(cancel.problem)
        await load()
    }

    private static func readDetails(
        _ context: HRFeatureContext, api: LiveAPI
    ) async -> Result<[DetailsRequest], APIProblem> {
        let result = await api.detailsRequests(context.scope)
        guard case let .success(rows) = result else { return result }
        guard Set(rows.map(\.id)).count == rows.count, rows.allSatisfy({ !$0.canDecide }) else {
            return .failure(APIProblem(.unreachable))
        }
        return result
    }

    private static func readServices(
        _ context: HRFeatureContext, api: LiveAPI
    ) async -> Result<[ServiceRequest], APIProblem> {
        let result = await api.serviceRequests(context.scope)
        guard case let .success(rows) = result else { return result }
        guard Set(rows.map(\.id)).count == rows.count, rows.allSatisfy({ !$0.canDecide }) else {
            return .failure(APIProblem(.unreachable))
        }
        return result
    }

    /// Only a current, exact terminal row is a read receipt. An omitted record is not cancelled.
    private static func readWithdrawal(
        _ item: OwnRequestCancellation, context: HRFeatureContext, api: LiveAPI
    ) async -> Result<UUID?, APIProblem> {
        switch item {
        case let .details(id):
            switch await readDetails(context, api: api) {
            case let .success(rows):
                guard let row = rows.first(where: { $0.id == id }) else { return .failure(.init(.outcomeUnknown)) }
                if row.status == .cancelled, !row.canCancel { return .success(id) }
                return row.status == .pending && row.canCancel ? .success(nil) : .failure(.init(.conflict))
            case let .failure(problem): return .failure(problem)
            }
        case let .service(id):
            switch await readServices(context, api: api) {
            case let .success(rows):
                guard let row = rows.first(where: { $0.id == id }) else { return .failure(.init(.outcomeUnknown)) }
                if row.status == .cancelled, !row.canCancel { return .success(id) }
                return row.status == .pending && row.canCancel ? .success(nil) : .failure(.init(.conflict))
            case let .failure(problem): return .failure(problem)
            }
        }
    }
}
