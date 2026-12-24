#if DEBUG
import Foundation

public enum TakeoverJourneyStart: String, Sendable {
    case signedOut
    case home
    case leave
    case detail
    case request
    case review
    case receipt
}

enum TakeoverJourneyRoute: Hashable {
    case myLeave
    case leaveDetail(Int)
    case requestLeave
    case reviewLeave
    case leaveReceipt(Int)
}

enum TakeoverJourneyProduct: String, CaseIterable, Identifiable {
    case hr
    case workplace

    var id: Self {
        self
    }
}

enum TakeoverJourneyTab: String, Hashable {
    case home
    case dina
    case more
}

enum TakeoverJourneyFilter: String, CaseIterable, Identifiable {
    case all
    case pending
    case approved
    case rejected
    case sample

    var id: Self {
        self
    }

    func includes(_ record: TakeoverJourneyRecord) -> Bool {
        switch self {
        case .all: true
        case .sample: record.isLocalSample
        case .pending: record.status == .pending && !record.isLocalSample
        case .approved: record.status == .approved
        case .rejected: record.status == .rejected
        }
    }
}

struct TakeoverJourneyDraft: Equatable {
    var typeID: String?
    var range = FiveFormDateRange(
        start: Date(timeIntervalSince1970: 1_801_353_600),
        end: Date(timeIntervalSince1970: 1_801_526_400)
    )
    var note = ""

    var isValid: Bool {
        guard let typeID else { return false }
        return Self.allowedTypes.contains(typeID) && range.isChronological
    }

    static let allowedTypes: Set<String> = ["sample-annual", "sample-sick", "sample-unpaid"]

    static func label(for typeID: String, arabic: Bool) -> String {
        switch (typeID, arabic) {
        case ("sample-annual", false): "Annual leave"
        case ("sample-annual", true): "إجازة سنوية"
        case ("sample-sick", false): "Sick leave"
        case ("sample-sick", true): "إجازة مرضية"
        case ("sample-unpaid", false): "Unpaid leave"
        case ("sample-unpaid", true): "إجازة بدون راتب"
        default: arabic ? "غير محدد" : "Not selected"
        }
    }
}

struct TakeoverJourneyRecord: Identifiable {
    let id: Int
    let type: String
    let start: Date
    let end: Date
    let days: Int?
    let status: FiveStatusKind
    let note: String
    let isLocalSample: Bool

    func statusLabel(arabic: Bool) -> String {
        isLocalSample
            ? (arabic ? "طلب تجريبي محفوظ" : "Sample saved")
            : status.defaultLabel(arabic: arabic)
    }
}

/// The entire review journey is local value state. A receipt can never imply a real submission.
struct TakeoverJourneySession {
    private struct LocalReceipt {
        let id: Int
        let draft: TakeoverJourneyDraft
    }

    var authenticated: Bool
    var product: TakeoverJourneyProduct = .hr
    var tab: TakeoverJourneyTab = .home
    var hrPath: [TakeoverJourneyRoute] = []
    var draft = TakeoverJourneyDraft()
    private(set) var reviewSnapshot: TakeoverJourneyDraft?
    private var localReceipts: [LocalReceipt] = []

    var query = ""
    var filter = TakeoverJourneyFilter.all
    var pageLimit = 3
    var listAnchor: Int?

    init(start: TakeoverJourneyStart) {
        authenticated = start != .signedOut
        switch start {
        case .signedOut, .home:
            break
        case .leave:
            hrPath = [.myLeave]
        case .detail:
            hrPath = [.myLeave, .leaveDetail(1)]
            listAnchor = 1
        case .request:
            hrPath = [.myLeave, .requestLeave]
        case .review, .receipt:
            draft.typeID = "sample-annual"
            hrPath = [.myLeave, .requestLeave]
            beginReview()
            if start == .receipt {
                submitReview()
            }
        }
    }

    mutating func openLeave() {
        product = .hr
        tab = .home
        hrPath = [.myLeave]
    }

    mutating func openRequest() {
        openLeave()
        hrPath.append(.requestLeave)
    }

    mutating func beginReview() {
        guard hrPath.last == .requestLeave, draft.isValid else { return }
        reviewSnapshot = draft
        hrPath.append(.reviewLeave)
    }

    mutating func editReview() {
        guard hrPath.last == .reviewLeave else { return }
        hrPath.removeLast()
    }

    mutating func cancelRequest() {
        guard hrPath.last == .requestLeave else { return }
        hrPath.removeLast()
    }

    @discardableResult
    mutating func submitReview() -> Int? {
        guard
            hrPath.last == .reviewLeave,
            let snapshot = reviewSnapshot,
            snapshot == draft,
            snapshot.isValid
        else { return nil }

        let id = 1000 + localReceipts.count
        localReceipts.append(LocalReceipt(id: id, draft: snapshot))
        hrPath = [.myLeave, .leaveReceipt(id)]
        draft = TakeoverJourneyDraft()
        reviewSnapshot = nil
        return id
    }

    mutating func showReceiptRecord(_ id: Int) {
        guard localReceipts.contains(where: { $0.id == id }) else { return }
        hrPath = [.myLeave, .leaveDetail(id)]
    }

    mutating func returnToList() {
        hrPath = [.myLeave]
    }

    mutating func resetListScope() {
        pageLimit = 3
        listAnchor = nil
    }

    mutating func clearFilters() {
        query = ""
        filter = .all
        resetListScope()
    }

    mutating func refreshList(arabic: Bool) {
        let count = filteredRecords(arabic: arabic).count
        pageLimit = max(3, min(pageLimit, count))
        if let listAnchor, !filteredRecords(arabic: arabic).contains(where: { $0.id == listAnchor }) {
            self.listAnchor = nil
        }
    }

    func records(arabic: Bool) -> [TakeoverJourneyRecord] {
        let saved = localReceipts.reversed().compactMap { receipt -> TakeoverJourneyRecord? in
            guard let typeID = receipt.draft.typeID else { return nil }
            return TakeoverJourneyRecord(
                id: receipt.id,
                type: TakeoverJourneyDraft.label(for: typeID, arabic: arabic),
                start: receipt.draft.range.start,
                end: receipt.draft.range.end,
                days: nil,
                status: .draft,
                note: receipt.draft.note,
                isLocalSample: true
            )
        }
        let fixtures = TakeoverLeaveSampleData(arabic: arabic).requests.map { request in
            TakeoverJourneyRecord(
                id: request.id,
                type: request.type,
                start: request.start,
                end: request.end,
                days: request.days,
                status: request.status,
                note: request.note,
                isLocalSample: false
            )
        }
        return saved + fixtures
    }

    func filteredRecords(arabic: Bool) -> [TakeoverJourneyRecord] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return records(arabic: arabic).filter { record in
            filter.includes(record) && (
                needle.isEmpty
                    || record.type.localizedCaseInsensitiveContains(needle)
                    || record.statusLabel(arabic: arabic).localizedCaseInsensitiveContains(needle)
                    || dateRange(record, arabic: arabic).localizedCaseInsensitiveContains(needle)
            )
        }
    }

    func dateRange(_ record: TakeoverJourneyRecord, arabic: Bool) -> String {
        TakeoverJourneyCopy(arabic: arabic).dateRange(record)
    }

    mutating func signOut() {
        self = TakeoverJourneySession(start: .signedOut)
    }
}
#endif
