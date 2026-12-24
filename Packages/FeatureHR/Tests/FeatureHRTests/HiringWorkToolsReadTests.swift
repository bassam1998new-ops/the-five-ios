import CoreAuth
@testable import FeatureHR
import Foundation
import Testing

@MainActor
struct HiringWorkToolsReadTests {
    @Test func currentFixtureSurfacesHaveRealListsAndAppropriateDetail() async {
        #if DEBUG
        let scope = scope()
        for arabic in [false, true] {
            for surface in HiringWorkToolsSurface.allCases {
                let fixture = HiringWorkToolsFixture(
                    scope: scope, authorityRevision: UUID(), navigationEpoch: UUID(), surface: surface, arabic: arabic
                )
                let model = HiringWorkToolsReadModel(api: fixture.api, authorization: HWTTestAuthorization(scope))
                model.setAccess(fixture.access)
                await model.load()
                if surface == .pipeline {
                    #expect(model.state == .unavailable)
                    #expect(model.visibleRows.isEmpty)
                    continue
                }
                #expect(model.visibleRows.count == 3)
                guard let row = model.visibleRows.first else {
                    Issue.record("Missing fixture row")
                    continue
                }
                model.search(row.title)
                #expect(model.visibleRows.map(\.id) == [row.id])
                await model.openDetail(row.id)
                if surface.hasSeparateDetail {
                    if case let .content(detail) = model.detailState {
                        #expect(detail.record.id == row.id)
                    } else {
                        Issue.record("Missing separately retrieved fixture detail")
                    }
                } else {
                    if case let .snapshot(detail) = model.detailState {
                        #expect(detail.id == row.id)
                        #expect(detail.facts.count >= row.facts.count)
                    } else {
                        Issue.record("Missing selected permitted list snapshot")
                    }
                }
                model.setAccess(nil)
                #expect(model.state == .idle)
                #expect(model.detailState == .idle)
                #expect(model.selectedID == nil)
                #expect(model.searchText.isEmpty)
            }
        }
        #endif
    }

    @Test func unknownDeniedAndPipelineNeverRead() async {
        let scope = scope()
        let api = HWTTestReader(window: HiringWorkToolsWindow(records: [], coverage: .complete))
        let model = HiringWorkToolsReadModel(api: api, authorization: HWTTestAuthorization(scope))
        model.setAccess(access(scope, .tasks, .unknown))
        await model.load()
        #expect(model.state == .unavailable)
        model.setAccess(access(scope, .tasks, .denied))
        await model.load()
        #expect(model.state == .denied)
        model.setAccess(access(scope, .pipeline, .granted(HiringWorkToolsGrant(listIDs: [], detailIDs: []))))
        await model.load()
        #expect(model.state == .unavailable)
        #expect(await api.listCalls() == 0)
        #expect(await api.detailCalls() == 0)
    }

    @Test func limitedEmptyIsNotVerifiedZeroAndLocalSearchNeverInventsPagination() async {
        let scope = scope()
        let input = access(scope, .tasks, grant([1, 2, 3], details: []))
        let api = HWTTestReader(window: HiringWorkToolsWindow(records: [], coverage: .limited))
        let model = HiringWorkToolsReadModel(api: api, authorization: HWTTestAuthorization(scope), pageSize: 1)
        model.setAccess(input)
        await model.load()
        #expect(model.state == .unavailable)
        await api.replace(HiringWorkToolsWindow(records: [], coverage: .complete))
        await model.load()
        #expect(model.state == .empty)
        await api.replace(HiringWorkToolsWindow(records: [
            row(1, "Review checklist", .open),
            row(2, "Update directory", .open),
            row(3, "Collect monitor", .done),
        ], coverage: .limited))
        await model.load()
        #expect(model.visibleRows.count == 1)
        #expect(model.canRevealMore)
        let calls = await api.listCalls()
        model.revealMore()
        #expect(model.visibleRows.count == 2)
        model.selectFilter(.done)
        #expect(model.visibleRows.map(\.id) == [id(3)])
        model.search("missing")
        #expect(model.visibleRows.isEmpty)
        #expect(await api.listCalls() == calls)
    }

    @Test func foreignDuplicateOrWrongScopeRowsFailEntireWindow() async {
        let scope = scope()
        let api = HWTTestReader(window: HiringWorkToolsWindow(records: [
            row(1, "Allowed", .open), row(2, "Foreign", .done),
        ], coverage: .complete))
        let model = HiringWorkToolsReadModel(api: api, authorization: HWTTestAuthorization(scope))
        model.setAccess(access(scope, .tasks, grant([1], details: [1])))
        await model.load()
        #expect(model.state == .unavailable)
        await api.replace(HiringWorkToolsWindow(
            records: [row(1, "Allowed", .open), row(1, "Duplicate", .done)],
            coverage: .complete
        ))
        await model.load()
        #expect(model.state == .unavailable)
        await api.replace(HiringWorkToolsWindow(records: [row(1, "Allowed", .open)], coverage: .complete))
        await api.overrideAccess(access(scope, .tasks, grant([1], details: [1])))
        await model.load()
        #expect(model.state == .unavailable)
        #expect(model.visibleRows.isEmpty)
    }

    @Test func listReadDoesNotGrantDetailsAndForeignSnapshotNeverPublishes() async {
        let scope = scope()
        let list = row(1, "Allowed", .open)
        let api = HWTTestReader(window: HiringWorkToolsWindow(records: [list], coverage: .complete))
        let model = HiringWorkToolsReadModel(api: api, authorization: HWTTestAuthorization(scope))
        model.setAccess(access(scope, .tasks, grant([1], details: [])))
        await model.load()
        #expect(!model.canOpen(id(1)))
        await model.openDetail(id(1))
        #expect(model.detailState == .idle)
        #expect(await api.detailCalls() == 0)
        let contaminated = HiringWorkToolsWindow(
            records: [list], coverage: .complete, snapshotDetails: [row(2, "Foreign detail", .open)]
        )
        await api.replace(contaminated)
        model.setAccess(access(scope, .tasks, grant([1], details: [1])))
        await model.load()
        #expect(model.state == .unavailable)
        #expect(model.selectedID == nil)
    }

    @Test func separateDetailMustMatchRecordAndIndependentRelatedGrant() async {
        let scope = scope()
        let listed = HiringWorkToolsRecord(id: id(1), surface: .projects, title: "Project", status: .active)
        let foreign = HiringWorkToolsRelatedRow(
            id: id(3), subjectID: id(4), facts: [.init(.memberRole, "Unauthorized member")]
        )
        let api = HWTTestReader(
            window: HiringWorkToolsWindow(records: [listed], coverage: .complete),
            detail: HiringWorkToolsDetail(record: listed, related: [foreign])
        )
        let model = HiringWorkToolsReadModel(api: api, authorization: HWTTestAuthorization(scope))
        model.setAccess(access(scope, .projects, grant([1], details: [1])))
        await model.load()
        await model.openDetail(id(1))
        #expect(model.detailState == .unavailable)
        await api.replaceDetail(HiringWorkToolsDetail(record: HiringWorkToolsRecord(
            id: id(2), surface: .projects, title: "Wrong project", status: .active
        )))
        await model.openDetail(id(1))
        #expect(model.detailState == .unavailable)
        await api.replaceDetail(HiringWorkToolsDetail(record: listed, related: [foreign]))
        let allowed = HiringWorkToolsGrant(listIDs: [id(1)], detailIDs: [id(1)], relatedSubjectIDs: [id(4)])
        model.setAccess(access(scope, .projects, .granted(allowed)))
        await model.load()
        await model.openDetail(id(1))
        #expect(model.detailState == .content(HiringWorkToolsDetail(record: listed, related: [foreign])))
    }

    @Test func roleAggregateAndMalformedFieldsRequireIndependentValidation() async {
        let scope = scope()
        let role = HiringWorkToolsRecord(id: id(1), surface: .roles, title: "Role", status: .open)
        let roleDetail = HiringWorkToolsRecord(
            id: role.id, surface: .roles, title: role.title, status: .open, facts: [.init(.applications, "3")]
        )
        let api = HWTTestReader(
            window: HiringWorkToolsWindow(records: [role], coverage: .complete),
            detail: HiringWorkToolsDetail(record: roleDetail)
        )
        let model = HiringWorkToolsReadModel(api: api, authorization: HWTTestAuthorization(scope))
        model.setAccess(access(scope, .roles, grant([1], details: [1])))
        await model.load()
        await model.openDetail(role.id)
        #expect(model.detailState == .unavailable)
        let grant = HiringWorkToolsGrant(listIDs: [role.id], detailIDs: [role.id], allowsRelatedSummary: true)
        model.setAccess(access(scope, .roles, .granted(grant)))
        await model.load()
        await model.openDetail(role.id)
        #expect(model.detailState == .content(HiringWorkToolsDetail(record: roleDetail)))
        let invalidRole = HiringWorkToolsRecord(
            id: role.id, surface: .roles, title: role.title, status: .open, facts: [.init(.vacancies, "-1")]
        )
        await api.replace(HiringWorkToolsWindow(records: [invalidRole], coverage: .complete))
        await model.load()
        #expect(model.state == .unavailable)
    }

    @Test func lateListAndDetailCannotRestoreRetiredAccess() async {
        let scope = scope()
        let auth = HWTTestAuthorization(scope)
        let delayed = HWTDeferredReader()
        let model = HiringWorkToolsReadModel(api: delayed, authorization: auth)
        let old = access(scope, .tasks, grant([1], details: [1]))
        model.setAccess(old)
        let task = Task { await model.load() }
        await delayed.waitUntilStarted()
        let next = access(scope, .assets, .unknown)
        model.setAccess(next)
        await delayed.finish(.success(
            HiringWorkToolsWindow(records: [row(1, "Old", .open)], coverage: .complete),
            access: old
        ))
        await task.value
        #expect(model.state == .idle)
        #expect(model.access == next)
        #expect(model.visibleRows.isEmpty)

        let project = HiringWorkToolsRecord(id: id(1), surface: .projects, title: "Old project", status: .active)
        let detailAPI = HWTDeferredDetailReader(project)
        let detailModel = HiringWorkToolsReadModel(api: detailAPI, authorization: auth)
        let projectAccess = access(scope, .projects, grant([1], details: [1]))
        detailModel.setAccess(projectAccess)
        await detailModel.load()
        let detailTask = Task { await detailModel.openDetail(project.id) }
        await detailAPI.waitUntilStarted()
        detailModel.setAccess(nil)
        await auth.replace(nil)
        await detailAPI.finish(.success(HiringWorkToolsDetail(record: project), access: projectAccess))
        await detailTask.value
        #expect(detailModel.detailState == .idle)
        #expect(detailModel.selectedID == nil)
        #expect(detailModel.state == .idle)
    }

    @Test func defaultReleaseAdapterNeverReturnsFixtures() async {
        let scope = scope()
        let model = HiringWorkToolsReadModel(authorization: HWTTestAuthorization(scope))
        model.setAccess(access(scope, .tasks, grant([1], details: [1])))
        await model.load()
        #expect(model.state == .unavailable)
        #expect(model.visibleRows.isEmpty)
    }
}

private func id(_ value: UInt8) -> UUID {
    UUID(uuid: (0, 0, 0, 0, 0, 0, 0x40, 0, 0x80, 0, 0, 0, 0, 0, 0, value))
}

private func scope() -> SessionScope {
    SessionScope(
        userID: "hwt-fixture-user", sessionID: "hwt-fixture-session", organizationID: "hwt-fixture-org",
        personID: "hwt-fixture-person", generation: UUID()
    )
}

private func grant(_ lists: [UInt8], details: [UInt8]) -> HiringWorkToolsPermission {
    .granted(HiringWorkToolsGrant(listIDs: Set(lists.map(id)), detailIDs: Set(details.map(id))))
}

private func access(
    _ scope: SessionScope, _ surface: HiringWorkToolsSurface, _ permission: HiringWorkToolsPermission
) -> HiringWorkToolsAccess {
    HiringWorkToolsAccess(
        scope: scope, authorityRevision: UUID(), navigationEpoch: UUID(),
        surface: surface, permission: permission
    )
}

private func row(_ identifier: UInt8, _ title: String, _ status: HiringWorkToolsStatus) -> HiringWorkToolsRecord {
    HiringWorkToolsRecord(id: id(identifier), surface: .tasks, title: title, status: status)
}
