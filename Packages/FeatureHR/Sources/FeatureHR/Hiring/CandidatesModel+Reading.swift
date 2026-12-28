import CoreNetwork
import Foundation

/// The list and the role names, as the server answers the filters.
extension CandidatesModel {
    var list: LiveLoad<HiringCandidateList> {
        pages.load
    }

    var roles: LiveLoad<HiringRoleList> {
        rolePages.load
    }

    /// The role, stage and name search the server is asked for.
    var question: Question {
        Question(
            roleID: roleFilter, stage: stageFilter,
            search: query.trimmingCharacters(in: .whitespacesAndNewlines), archived: showsArchived
        )
    }

    var isFiltered: Bool {
        question != Question(roleID: nil, stage: nil, search: "", archived: showsArchived)
    }

    func questionChanged(debounce: Duration = .milliseconds(350)) async {
        guard await pages.settle(question, debounce: debounce) else { return }
        await reload()
    }

    /// - Parameter atLeast: the board needs more people at once than the first page of the list.
    func reload(atLeast: Int = 0) async {
        if let problem = await pages.reload(question, atLeast: atLeast, read: read) {
            await tell(problem)
        }
        if list.value != nil {
            await checkIntake()
            let all = HiringPages<HiringNoQuestion, HiringRoleList>.everything
            _ = await rolePages.reload(HiringNoQuestion(), atLeast: all) { [api, scope] in
                await api.hiringRoles(scope, limit: $1, offset: $2)
            }
            await interviews.probe()
        }
    }

    /// Reads a changed candidate again, and the list they may have left or joined.
    func reloadAfterChange(_ id: UUID) async {
        await open(id, fresh: false)
        await reload()
    }

    func loadMore() async {
        if let problem = await pages.loadMore(read: read) {
            await tell(problem)
        }
    }

    private func read(
        _ question: Question, limit: Int, offset: Int
    ) async -> Result<HiringCandidateList, APIProblem> {
        await api.hiringCandidates(
            scope, roleID: question.roleID, stage: question.stage, search: question.search,
            archived: question.archived, limit: limit, offset: offset
        )
    }
}
