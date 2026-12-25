import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

private func hiringPage() async throws -> SignedIn {
    try await SignedIn(.owner, server: PreviewServer(enabling: ["hiring"]))
}

@MainActor
@Suite("Hiring filters and pages")
struct HiringFilterTests {
    @Test func roleStatusAndTitleSearchAreAskedOfTheServer() async throws {
        let signedIn = try await hiringPage()
        let model = try await RolesModel(context: signedIn.context(features: ["hiring"]))
        await model.questionChanged(debounce: .zero)
        #expect(model.rows.count == 3)
        model.filter = .placed
        await model.questionChanged(debounce: .zero)
        #expect(model.rows.map(\.title) == ["Sample Driver"])
        #expect(model.list.value?.total == 1)
        model.filter = .all
        model.query = " account "
        await model.questionChanged(debounce: .zero)
        #expect(model.rows.map(\.title) == ["Sample Accountant"])
        model.query = "Finance"
        await model.questionChanged(debounce: .zero)
        #expect(model.rows.isEmpty && model.isFiltered, "the server searches titles only")
    }

    @Test func aLongRoleListReadsOnAndARefreshKeepsWhatWasShown() async throws {
        let signedIn = try await hiringPage()
        let model = try await RolesModel(context: signedIn.context(features: ["hiring"]), pageSize: 2)
        await model.reload()
        #expect(model.rows.count == 2 && model.pages.hasMore)

        await signedIn.server.failNext("/hiring/roles", .offline)
        await model.loadMore()
        #expect(model.pages.moreProblem?.kind == .unreachable)
        #expect(model.rows.count == 2, "what was read stays")

        await model.loadMore()
        #expect(model.rows.count == 3 && !model.pages.hasMore)
        #expect(model.pages.moreProblem == nil)
        #expect(Set(model.rows.map(\.id)).count == 3)
        await model.reload()
        #expect(model.rows.count == 3)
    }

    @Test func candidateRoleStageAndNameAreAskedOfTheServer() async throws {
        let signedIn = try await hiringPage()
        let model = try await CandidatesModel(context: signedIn.context(features: ["hiring"]))
        await model.questionChanged(debounce: .zero)
        let designer = try #require(model.roles.value?.roles.first { $0.title == "Sample Designer" })

        model.stageFilter = .screen
        await model.questionChanged(debounce: .zero)
        #expect(model.rows.map(\.name) == ["Nour Example"])
        #expect(model.applications.isEmpty, "stages are not read person by person to filter")

        model.stageFilter = nil
        model.roleFilter = designer.id
        await model.questionChanged(debounce: .zero)
        #expect(model.rows.map(\.name) == ["Karim Example"])

        model.roleFilter = nil
        model.query = "salma"
        await model.questionChanged(debounce: .zero)
        #expect(model.rows.map(\.name) == ["Salma Example"])
        model.query = "nobody"
        await model.questionChanged(debounce: .zero)
        #expect(model.rows.isEmpty && model.isFiltered && model.pages.hasLoaded)
    }

    @Test func candidatesReadOnAndTheBoardReadsMoreThanOnePage() async throws {
        let signedIn = try await hiringPage()
        let context = try await signedIn.context(features: ["hiring"])
        let list = CandidatesModel(context: context, pageSize: 1)
        await list.reload()
        #expect(list.list.value?.candidates.count == 1 && list.pages.hasMore)
        await list.loadMore()
        #expect(list.list.value?.candidates.count == 2)

        let board = CandidatesModel(context: context, pageSize: 1)
        await board.reload(atLeast: CandidatesModel.indexLimit)
        #expect(board.list.value?.candidates.count == 4 && !board.pages.hasMore)
    }

    @Test func linksReadOn() async throws {
        let signedIn = try await hiringPage()
        let model = try await HiringLinksModel(context: signedIn.context(features: ["hiring"]), pageSize: 1)
        await model.reload()
        model.startNew()
        model.label = "Sample campaign"
        await model.save()
        await model.reload()
        #expect(model.rows.count == 1 && model.pages.hasMore)
        await model.loadMore()
        #expect(model.rows.count == 2 && !model.pages.hasMore)
    }

    @Test func linkAndInterviewFiltersReachTheServer() async throws {
        let signedIn = try await hiringPage()
        let api = signedIn.api
        let roles = try await api.hiringRoles(signedIn.scope).get().roles
        let accountant = try #require(roles.first { $0.title == "Sample Accountant" }).id
        let designer = try #require(roles.first { $0.title == "Sample Designer" }).id

        #expect(try await api.hiringLinks(signedIn.scope, roleID: accountant, status: "active").get().total == 1)
        #expect(try await api.hiringLinks(signedIn.scope, roleID: designer).get().total == 0)
        #expect(try await api.hiringLinks(signedIn.scope, status: "paused").get().total == 0)

        let done = try await api.hiringInterviews(signedIn.scope, status: .completed).get()
        #expect(done.interviews.map(\.candidateName) == ["Karim Example"])
        #expect(try await api.hiringInterviews(signedIn.scope, applicationID: UUID()).get().total == 0)
    }

    @Test func aListReadInFullFollowsEveryPage() async {
        let ids = (0 ..< 250).map { _ in UUID() }
        var asked: [[Int]] = []
        let pages = HiringPages<HiringNoQuestion, NumberList>()
        _ = await pages.reload(HiringNoQuestion(), atLeast: 500) { _, limit, offset in
            asked.append([limit, offset])
            let rows = ids.dropFirst(offset).prefix(limit).map { NumberList.Row(id: $0) }
            return .success(NumberList(rows: rows, total: ids.count))
        }
        #expect(asked == [[100, 0], [100, 100], [100, 200]])
        #expect(pages.load.value?.rows.map(\.id) == ids && !pages.hasMore)
    }

    @Test func leaveStatusIsAskedOfTheServerAndTheWholeListIsKept() async throws {
        let page = try await EmployeePage()
        let model = try LeaveModel(context: page.context)
        await model.load()
        let everything = model.allRequests
        let open = try #require(everything.first { $0.status == .pending })

        model.filter = .pending
        await model.loadMatching()
        #expect(model.matching.value?.allSatisfy { $0.status == .pending } == true)
        #expect(model.shownRequests.contains { $0.id == open.id })
        #expect(model.allRequests == everything)

        await model.withdraw(open.id)
        #expect(!model.shownRequests.contains { $0.id == open.id })
        #expect(model.request(open.id)?.status == .cancelled)

        model.filter = nil
        #expect(model.shownRequests.count == everything.count)
    }
}

private struct NumberList: HiringList {
    struct Row: Identifiable, Equatable {
        let id: UUID
    }

    let rows: [Row]
    let total: Int
}
