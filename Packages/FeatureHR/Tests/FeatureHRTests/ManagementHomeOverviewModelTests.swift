import CoreContracts
@testable import CoreNetwork
import CoreObservability
@testable import FeatureHR
import Foundation
import HTTPTypes
import OpenAPIRuntime
import Testing

@MainActor
private final class HomeTestClock {
    var now = Date()
}

/// Hold only the synthetic Home answer; use the existing preview transport for every other call.
private actor HeldHomeWire: ClientTransport {
    let server: PreviewServer
    private var held = false
    private var released = false
    private var continuation: CheckedContinuation<Void, Never>?

    init(server: PreviewServer) { self.server = server }

    func send(
        _ request: HTTPRequest, body: HTTPBody?, baseURL: URL, operationID: String
    ) async throws -> (HTTPResponse, HTTPBody?) {
        let response = try await server.send(request, body: body, baseURL: baseURL, operationID: operationID)
        if operationID == "getHomeDashboard", !released {
            held = true
            await withCheckedContinuation { continuation = $0 }
        }
        return response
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
@Suite("Management Home current visible overview")
struct ManagementHomeOverviewModelTests {
    private let features: Set<HRServerFeature> = [.home, .people, .hiring, .leave, .attendanceTeam]
    private let pages: Set<HRSpaceDestination> = [
        .management(.home), .management(.people), .management(.roles), .management(.candidates),
        .management(.requests), .management(.leaves), .management(.attendance),
    ]

    @Test func tileCountsDoNotGrantTheirDestinationAndDeniedQueuesAreNotShown() async throws {
        let me = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let model = try await ManagementHomeOverviewModel(context: context(me, pages: pages))
        await model.load()
        let overview = try #require(model.current(on: today)?.overview)
        let tiles = model.visibleTiles(overview)
        #expect(tiles.map(\.id) == [.people, .roles, .interviews])
        let interviews = try #require(tiles.last)
        #expect(model.destination(interviews) == nil)
        let people = try #require(tiles.first)
        #expect(model.destination(people) == .management(.people))

        let limited = try await ManagementHomeOverviewModel(
            context: context(me, pages: [.management(.home)])
        )
        await limited.load()
        let overviewOnly = try #require(limited.current(on: today)?.overview)
        #expect(limited.visibleTiles(overviewOnly).isEmpty)
        #expect(limited.approvalReading(overviewOnly, attendance: false) == nil)
        #expect(limited.approvalReading(overviewOnly, attendance: true) == nil)
    }

    @Test func featureOffNeverReadsHome() async throws {
        let me = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let model = try await ManagementHomeOverviewModel(context: context(me, on: [], pages: pages))
        let before = await me.server.requests
        await model.load()
        #expect(!model.isAdmitted && model.current(on: today) == nil)
        #expect(await me.server.requests == before)
    }

    @Test func theNextDayAndRetiredLeaseNeverKeepPriorCountsOrShortcuts() async throws {
        let me = try await SignedIn(.owner, server: PreviewServer(enabling: features))
        let route = HRFeatureRetirement()
        let clock = HomeTestClock()
        let ctx = try await context(me, pages: pages, retirement: route)
        let model = ManagementHomeOverviewModel(context: ctx, now: { clock.now })
        await model.load()
        let old = try #require(model.current(on: today)?.overview)
        let tile = try #require(old.tiles.first)
        #expect(model.destination(tile) == .management(.people))
        clock.now = clock.now.addingTimeInterval(86400)
        #expect(model.current(on: today) == nil && model.visibleTiles(old).isEmpty)
        #expect(model.destination(tile) == nil)
        route.retire()
        #expect(model.dashboard.value == nil)
        let before = await me.server.requests
        await model.load()
        #expect(await me.server.requests == before)
    }

    @Test(arguments: [true, false])
    func aLateHomeResponseCannotRepopulateARetiredRouteOrOldDay(retireRoute: Bool) async throws {
        let server = PreviewServer(enabling: features)
        let me = try await SignedIn(.owner, server: server)
        let route = HRFeatureRetirement()
        let clock = HomeTestClock()
        let wire = HeldHomeWire(server: server)
        let candidate = ServerConnection(
            address: "https://preview.example.invalid", build: 1, observability: Observability(),
            language: { "en" }, transport: wire
        )
        let connection = try #require(candidate)
        let ctx = try await context(
            me, pages: pages, retirement: route, api: connection.api(authorization: me.session)
        )
        let model = ManagementHomeOverviewModel(context: ctx, now: { clock.now })
        let reading = Task { await model.load() }
        defer {
            Task { await wire.release() }
            reading.cancel()
        }
        try #require(await wire.waitForResponse())
        if retireRoute {
            route.retire()
        } else {
            clock.now = clock.now.addingTimeInterval(86400)
        }
        await wire.release()
        await reading.value
        #expect(model.dashboard.value == nil && model.current(on: today) == nil)
        route.retire()
        let before = await server.requests
        await model.load()
        #expect(await server.requests == before)
    }

    private var today: String { WorkplaceTime.day(of: Date()) }

    private func context(
        _ me: SignedIn, on: Set<HRServerFeature>? = nil, pages: Set<HRSpaceDestination>,
        retirement: HRFeatureRetirement? = nil, api: LiveAPI? = nil
    ) async throws -> HRFeatureContext {
        let authority = try #require(await me.session.authority(for: me.scope))
        return HRFeatureContext(
            scope: me.scope, api: api ?? me.api, space: .management, organizationName: authority.organizationName,
            employeeID: authority.employeeID, destinations: pages, features: on ?? features, language: .english,
            open: { _ in }, report: { _ in }, account: HRAccountActions(setLanguage: { _ in }, signOut: {}),
            authorityRevision: authority.revision, retirement: retirement
        )
    }
}
