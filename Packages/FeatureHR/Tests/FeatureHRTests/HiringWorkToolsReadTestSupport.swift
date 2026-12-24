import CoreAuth
@testable import FeatureHR
import Foundation

actor HWTTestAuthorization: SessionAuthorizationProviding {
    private var scope: SessionScope?

    init(_ scope: SessionScope) {
        self.scope = scope
    }

    func replace(_ value: SessionScope?) {
        scope = value
    }

    func isCurrent(_ value: SessionScope) async -> Bool {
        scope == value
    }

    func authorizedCredential(for scope: SessionScope) async throws -> SessionCredential {
        throw SessionError.signedOut
    }

    func refreshCredential(after rejected: SessionCredential) async throws -> SessionCredential {
        throw SessionError
            .signedOut
    }

    func rejectCredential(_ rejected: SessionCredential) async {
        scope = nil
    }
}

actor HWTTestReader: HiringWorkToolsReadProviding {
    private var window: HiringWorkToolsWindow
    private var detailValue: HiringWorkToolsDetail?
    private var returnedAccess: HiringWorkToolsAccess?
    private var reads = 0
    private var details = 0

    init(window: HiringWorkToolsWindow, detail: HiringWorkToolsDetail? = nil) {
        self.window = window
        detailValue = detail
    }

    func list(_ access: HiringWorkToolsAccess) async -> HiringWorkToolsReadResult<HiringWorkToolsWindow> {
        reads += 1
        return .success(window, access: returnedAccess ?? access)
    }

    func detail(_ id: UUID, access: HiringWorkToolsAccess) async -> HiringWorkToolsReadResult<HiringWorkToolsDetail> {
        details += 1
        guard let detailValue else { return .unavailable }
        return .success(detailValue, access: returnedAccess ?? access)
    }

    func replace(_ next: HiringWorkToolsWindow) {
        window = next
    }

    func replaceDetail(_ next: HiringWorkToolsDetail) {
        detailValue = next
    }

    func overrideAccess(_ access: HiringWorkToolsAccess) {
        returnedAccess = access
    }

    func listCalls() -> Int {
        reads
    }

    func detailCalls() -> Int {
        details
    }
}

actor HWTDeferredReader: HiringWorkToolsReadProviding {
    private var continuation: CheckedContinuation<HiringWorkToolsReadResult<HiringWorkToolsWindow>, Never>?
    private var waiting: CheckedContinuation<Void, Never>?

    func list(_ access: HiringWorkToolsAccess) async -> HiringWorkToolsReadResult<HiringWorkToolsWindow> {
        await withCheckedContinuation {
            continuation = $0
            waiting?.resume()
            waiting = nil
        }
    }

    func detail(_ id: UUID, access: HiringWorkToolsAccess) async -> HiringWorkToolsReadResult<HiringWorkToolsDetail> {
        .unavailable
    }

    func waitUntilStarted() async {
        if continuation != nil {
            return
        }
        await withCheckedContinuation { waiting = $0 }
    }

    func finish(_ value: HiringWorkToolsReadResult<HiringWorkToolsWindow>) {
        continuation?.resume(returning: value)
        continuation = nil
    }
}

actor HWTDeferredDetailReader: HiringWorkToolsReadProviding {
    private let record: HiringWorkToolsRecord
    private var continuation: CheckedContinuation<HiringWorkToolsReadResult<HiringWorkToolsDetail>, Never>?
    private var waiting: CheckedContinuation<Void, Never>?

    init(_ record: HiringWorkToolsRecord) {
        self.record = record
    }

    func list(_ access: HiringWorkToolsAccess) async -> HiringWorkToolsReadResult<HiringWorkToolsWindow> {
        .success(HiringWorkToolsWindow(records: [record], coverage: .complete), access: access)
    }

    func detail(_ id: UUID, access: HiringWorkToolsAccess) async -> HiringWorkToolsReadResult<HiringWorkToolsDetail> {
        await withCheckedContinuation {
            continuation = $0
            waiting?.resume()
            waiting = nil
        }
    }

    func waitUntilStarted() async {
        if continuation != nil {
            return
        }
        await withCheckedContinuation { waiting = $0 }
    }

    func finish(_ result: HiringWorkToolsReadResult<HiringWorkToolsDetail>) {
        continuation?.resume(returning: result)
        continuation = nil
    }
}
