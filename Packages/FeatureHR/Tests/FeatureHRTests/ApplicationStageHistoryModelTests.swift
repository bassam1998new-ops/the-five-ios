import CoreContracts
@testable import CoreNetwork
import CoreObservability
@testable import FeatureHR
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

enum StageParentFault: CaseIterable, Equatable, Sendable {
    case falseEnvelope, missingCandidateArchive, missingApplicationArchive
    case malformedCandidateArchive, malformedApplicationArchive
}

enum StageChangeScenario: Equatable, Sendable {
    case held, revisedCandidate, revisedApplication
    case parentFault(StageParentFault, afterHistory: Bool)
}

private actor StageChangeWire: ClientTransport {
    let server: PreviewServer
    let scenario: StageChangeScenario
    private var candidateReads = 0
    private(set) var historyReads = 0
    private var held = false
    private var released = false
    private var continuation: CheckedContinuation<Void, Never>?

    init(server: PreviewServer, scenario: StageChangeScenario) {
        self.server = server
        self.scenario = scenario
    }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let (response, content) = try await server.send(request, body: body, baseURL: baseURL, operationID: operationID)
        if operationID == "getHiringApplicationsIdStageevents" {
            historyReads += 1
            if scenario == .held, !released {
                held = true
                await withCheckedContinuation { continuation = $0 }
            }
        } else if operationID == "getHiringCandidate", let content, response.status.code == 200 {
            candidateReads += 1
            guard shouldModifyParent else { return (response, content) }
            let bytes = try await Data(collecting: content, upTo: 256 * 1024)
            guard var envelope = try JSONSerialization.jsonObject(with: bytes) as? [String: Any],
                  var data = envelope["data"] as? [String: Any]
            else { return (response, HTTPBody(bytes)) }
            // Same identities and same instant; changed original version text must not pass.
            let existingApplications = data["applications"] as? [[String: Any]]
            if scenario == .revisedCandidate, var candidate = data["candidate"] as? [String: Any] {
                candidate["updatedAt"] = changedVersion(candidate["updatedAt"])
                data["candidate"] = candidate
            } else if scenario == .revisedApplication, var apps = existingApplications, !apps.isEmpty {
                apps[0]["updatedAt"] = changedVersion(apps[0]["updatedAt"])
                data["applications"] = apps
            }
            if case let .parentFault(fault, _) = scenario {
                try corruptParent(fault, envelope: &envelope, data: &data)
                if !released {
                    held = true
                    await withCheckedContinuation { continuation = $0 }
                }
            }
            envelope["data"] = data
            return try (response, HTTPBody(JSONSerialization.data(withJSONObject: envelope)))
        }
        return (response, content)
    }

    private var shouldModifyParent: Bool {
        switch scenario {
        case .held: false
        case .revisedCandidate, .revisedApplication: historyReads > 0
        case let .parentFault(_, afterHistory): candidateReads > 1 && (historyReads > 0) == afterHistory
        }
    }

    private func corruptParent(
        _ fault: StageParentFault, envelope: inout [String: Any], data: inout [String: Any]
    ) throws {
        switch fault {
        case .falseEnvelope:
            envelope["ok"] = false
        case .missingCandidateArchive, .malformedCandidateArchive:
            var candidate = try #require(data["candidate"] as? [String: Any])
            candidate["archivedAt"] = fault == .missingCandidateArchive ? nil : "not-a-date"
            data["candidate"] = candidate
        case .missingApplicationArchive, .malformedApplicationArchive:
            var applications = try #require(data["applications"] as? [[String: Any]])
            try #require(!applications.isEmpty)
            applications[0]["archivedAt"] = fault == .missingApplicationArchive ? nil : "not-a-date"
            data["applications"] = applications
        }
    }

    private func changedVersion(_ value: Any?) -> String {
        guard let value = value as? String, value.hasSuffix("Z") else { return "2030-01-01T00:00:00Z" }
        return String(value.dropLast()) + "+00:00"
    }

    func waitForResponse() async -> Bool {
        for _ in 0 ..< 400 {
            if held { return true }
            do { try await Task.sleep(for: .milliseconds(25)) } catch { return false }
        }
        return false
    }

    func release() {
        released = true
        continuation?.resume()
        continuation = nil
    }
}

@MainActor
@Suite("Selected application stage history retirement")
struct ApplicationStageHistoryModelTests {
    private let features: Set<HRServerFeature> = [.hiring]
    private let candidate = UUID(uuidString: "00000000-0000-4000-8000-000000007101") ?? UUID()
    private let other = UUID(uuidString: "00000000-0000-4000-8000-000000007102") ?? UUID()

    @Test func paginationRetainsExactlyTheSameApplicationAndPauseClearsIt() async throws {
        let me = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let parent = try await parent(me)
        let selected = try selection(parent)
        let model = ApplicationStageHistoryModel(parent: parent, selection: selected, pageSize: 1)
        await model.activate()
        let first = try #require(model.snapshot)
        #expect(first.events.count == 1 && first.nextOffset == 1)
        await model.more()
        let all = try #require(model.snapshot)
        #expect(all.events.count == 2 && all.nextOffset == nil)
        model.pause()
        #expect(model.snapshot == nil)
        let before = await me.server.requests
        await model.more()
        #expect(await me.server.requests == before)
    }

    @Test func aReplacementOfTheSameSelectionRetiresTheFormerPage() async throws {
        let me = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let parent = try await parent(me)
        let selected = try selection(parent)
        let first = ApplicationStageHistoryModel(parent: parent, selection: selected, pageSize: 1)
        let second = ApplicationStageHistoryModel(parent: parent, selection: selected)
        await first.activate()
        await second.activate()
        #expect(first.isInvalidated && first.snapshot == nil && second.snapshot != nil)
        let before = await me.server.requests
        await first.more()
        #expect(await me.server.requests == before)
    }

    @Test(arguments: [StageChangeScenario.revisedCandidate, .revisedApplication])
    func changedRevisionWithSameIDsDiscardsTheRead(_ scenario: StageChangeScenario) async throws {
        let server = PreviewServer(enabling: features)
        let me = try await SignedIn(.owner, server: server)
        let held = StageChangeWire(server: server, scenario: scenario)
        let parent = try await parent(me, transport: held)
        let model = try ApplicationStageHistoryModel(parent: parent, selection: selection(parent))
        await model.activate()
        #expect(model.isInvalidated && model.snapshot == nil)
        #expect(model.phase == .failed(APIProblem(.conflict)))
        #expect(await server.writeKeys.isEmpty)
    }

    @Test(arguments: StageParentFault.allCases, [false, true])
    func malformedParentBeforeOrAfterHistoryNeverProvesAnActiveSelection(
        _ fault: StageParentFault, afterHistory: Bool
    ) async throws {
        let server = PreviewServer(enabling: features)
        let me = try await SignedIn(.owner, server: server)
        let held = StageChangeWire(server: server, scenario: .parentFault(fault, afterHistory: afterHistory))
        let parent = try await parent(me, transport: held)
        let model = try ApplicationStageHistoryModel(parent: parent, selection: selection(parent))
        let reading = Task { await model.activate() }
        defer {
            reading.cancel()
            Task { await held.release() }
        }
        try #require(await held.waitForResponse())
        #expect(model.snapshot == nil)
        #expect(await held.historyReads == (afterHistory ? 1 : 0))
        await held.release()
        await reading.value
        #expect(model.snapshot == nil && model.phase == .failed(APIProblem(.unreachable)))
        #expect(await held.historyReads == (afterHistory ? 1 : 0))
        #expect(await server.writeKeys.isEmpty)
    }

    @Test func anotherCandidateSelectedBeforeTheAnswerCannotExposeOldHistory() async throws {
        let server = PreviewServer(enabling: features)
        let me = try await SignedIn(.owner, server: server)
        let held = StageChangeWire(server: server, scenario: .held)
        let parent = try await parent(me, transport: held)
        let model = try ApplicationStageHistoryModel(parent: parent, selection: selection(parent), pageSize: 1)
        let reading = Task { await model.activate() }
        defer {
            Task { await held.release() }
            reading.cancel()
        }
        try #require(await held.waitForResponse())
        await parent.open(other)
        #expect(model.isInvalidated && model.snapshot == nil)
        await held.release()
        await reading.value
        #expect(model.snapshot == nil && parent.detail.value?.candidate.id == other)
        let before = await server.requests
        await model.more()
        #expect(await server.requests == before)
    }

    @Test func featureOrRouteRetirementBlocksHistoryBeforeAndAfterRead() async throws {
        let server = PreviewServer(enabling: features)
        let me = try await SignedIn(.owner, server: server)
        let route = HRFeatureRetirement()
        let parent = try await parent(me, retirement: route)
        let selected = try selection(parent)
        let model = ApplicationStageHistoryModel(parent: parent, selection: selected)
        await model.activate()
        #expect(model.snapshot != nil)
        route.retire()
        #expect(model.snapshot == nil && model.isInvalidated)
        let before = await server.requests
        await model.reload()
        let stale = ApplicationStageHistoryModel(parent: parent, selection: selected)
        await stale.activate()
        #expect(stale.snapshot == nil)
        #expect(await server.requests == before)
    }

    private func parent(
        _ me: SignedIn, transport: (any ClientTransport)? = nil, retirement: HRFeatureRetirement? = nil
    ) async throws -> CandidatesModel {
        let api: LiveAPI
        if let transport {
            let candidate = ServerConnection(
                address: "https://preview.example.invalid", build: 1, observability: Observability(),
                language: { "en" }, transport: transport
            )
            let connection = try #require(candidate)
            api = connection.api(authorization: me.session)
        } else {
            api = me.api
        }
        let authority = try #require(await me.session.authority(for: me.scope))
        let context = HRFeatureContext(
            scope: me.scope, api: api, space: .management, organizationName: authority.organizationName,
            employeeID: authority.employeeID, destinations: [.management(.candidates)], features: features,
            language: .english, open: { _ in }, report: { _ in },
            account: HRAccountActions(setLanguage: { _ in }, signOut: {}),
            authorityRevision: authority.revision, retirement: retirement
        )
        let parent = CandidatesModel(context: context)
        await parent.open(candidate)
        return parent
    }

    private func selection(_ parent: CandidatesModel) throws -> ApplicationStageSelection {
        let detail = try #require(parent.detail.value)
        let application = try #require(detail.applications.first)
        return ApplicationStageSelection(candidate: detail.candidate, application: application)
    }
}
