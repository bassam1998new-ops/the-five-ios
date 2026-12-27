import CoreNetwork
import Foundation
import Observation

/// Editable strings remain distinct from a validated request; blank paid/overtime hours ask for the server default.
struct ShiftTemplateDraft: Equatable {
    var name = ""
    var start = "09:00"
    var end = "17:00"
    var days: Set<Int> = []
    var placeID: UUID?
    var hasBreak = false
    var overrides: [Int: ShiftTemplateHours] = [:]
    var paid = ""
    var overtime = ""

    init() {}

    init(_ details: ShiftTemplateDetails) {
        let template = details.template
        name = template.name
        start = template.start
        end = template.end
        days = Set(template.workdays)
        // The website asks the editor to choose again when the original place is no longer live.
        placeID = details.places.contains { $0.id == template.placeID && $0.live } ? template.placeID : nil
        hasBreak = template.hasBreak
        overrides = Dictionary(uniqueKeysWithValues: template.weekdayHours.map { ($0.day, $0) })
        paid = template.paidHours.map(Self.text) ?? ""
        overtime = template.overtimeAfterHours.map(Self.text) ?? ""
    }

    var edit: ShiftTemplateEdit? {
        let paidHours = PlaceDraft.number(paid, in: 0.5 ... 24)
        let overtimeHours = PlaceDraft.number(overtime, in: 0.5 ... 24)
        guard paidHours != nil || paid.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              overtimeHours != nil || overtime.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { return nil }
        let value = ShiftTemplateEdit(
            name: name.trimmingCharacters(in: .whitespacesAndNewlines), start: start, end: end,
            workdays: Array(days), placeID: placeID, hasBreak: hasBreak,
            weekdayHours: Array(overrides.values), paidHours: paidHours, overtimeAfterHours: overtimeHours
        )
        return value.isValid ? value : nil
    }

    mutating func setDay(_ day: Int, working: Bool) {
        if working {
            days.insert(day)
        } else {
            days.remove(day)
            overrides.removeValue(forKey: day)
        }
    }

    mutating func setCustom(_ day: Int, enabled: Bool) {
        guard days.contains(day) else { return }
        if enabled {
            overrides[day] = ShiftTemplateHours(day: day, start: start, end: end)
        } else {
            overrides.removeValue(forKey: day)
        }
    }

    private static func text(_ value: Double) -> String {
        value.rounded() == value && (0 ... 24).contains(value) ? String(Int(value)) : String(value)
    }
}

/// One original reviewed action is retained across reopening its editor. A lost answer never creates another key.
@MainActor
@Observable
final class ShiftTemplateModel {
    let id: UUID
    @ObservationIgnored private var context: HRFeatureContext
    @ObservationIgnored private let maySend: @MainActor () -> Bool
    @ObservationIgnored private lazy var reviewWrite = makeWrite()
    var write: SafeWrite<ShiftTemplateConfirmation, ShiftTemplateReceipt> { reviewWrite }
    @ObservationIgnored private var binding = UUID()
    private(set) var details: ShiftTemplateDetails?
    private(set) var preview: ShiftTemplatePreview?
    private(set) var problem: APIProblem?
    private(set) var detailsFailed = false
    private(set) var isLoading = false
    private(set) var isReviewing = false
    private(set) var isRetired = false
    private(set) var showsInvalid = false
    var draft = ShiftTemplateDraft()
    var reviewed = false
    @ObservationIgnored private var ticket: UUID?

    init(id: UUID, context: HRFeatureContext, maySend: @escaping @MainActor () -> Bool = { true }) {
        self.id = id
        self.context = context
        self.maySend = maySend
        observeRetirement()
    }

    private func makeWrite() -> SafeWrite<ShiftTemplateConfirmation, ShiftTemplateReceipt> {
        SafeWrite { [weak self] confirmed, key in
            guard let self, !isRetired, maySend(), context.isCurrent()
            else { return .failure(APIProblem(.denied)) }
            let admitted = context
            return await admitted.managementAPI.applyShiftTemplate(admitted.scope, key: key, confirmed)
        }
    }

    /// Explicit reentry from the same scope-bound store retains only the original pending key.
    /// A different authority is retired by the owner and is never rebound here.
    func bind(_ next: HRFeatureContext) {
        guard !isRetired, next.isCurrent(), next.scope == context.scope, next.space == context.space,
              next.authorityRevision == context.authorityRevision,
              !context.isCurrent() else { return }
        context = next
        binding = UUID()
        observeRetirement()
    }

    private func observeRetirement() {
        let original = binding
        context.onRetirement { [weak self] in
            guard let self, binding == original else { return }
            ticket = nil
            details = nil
            preview = nil
            draft = ShiftTemplateDraft()
            problem = nil
            isLoading = false
            isReviewing = false
            reviewed = false
            detailsFailed = false
            if !waitsForAnswer { write.clear() }
        }
    }

    var waitsForAnswer: Bool { write.isSending || write.unconfirmedDraft != nil }

    var receipt: ShiftTemplateReceipt? {
        if case let .confirmed(receipt) = write.phase { return receipt }
        return nil
    }

    var confirmation: ShiftTemplateConfirmation? {
        guard context.isCurrent(), !isRetired, maySend(), !isLoading, !detailsFailed, !waitsForAnswer, receipt == nil,
              let preview, draft.edit == preview.edit
        else { return nil }
        return preview.confirmation(reviewed: reviewed)
    }

    /// Explicitly reopening a previously confirmed editor displays fresh server facts, not the old form.
    func open() async {
        guard context.isCurrent(), !isRetired, !waitsForAnswer else { return }
        if receipt != nil {
            write.clear()
            details = nil
            preview = nil
            isReviewing = false
        }
        if isReviewing { backToEdit() }
        guard details == nil else { return }
        await load()
    }

    func load() async {
        guard context.isCurrent(), !isRetired, !waitsForAnswer, !isLoading else { return }
        let current = UUID()
        ticket = current
        isLoading = true
        problem = nil
        let answer = await context.managementAPI.shiftTemplate(context.scope, shift: id)
        guard ticket == current, context.isCurrent(), !isRetired else { return }
        isLoading = false
        guard !Task.isCancelled else { return }
        switch answer {
        case let .success(value):
            details = value
            draft = ShiftTemplateDraft(value)
        case let .failure(failure):
            problem = failure
            note(failure)
        }
    }

    func review() async {
        guard context.isCurrent(), !isRetired, maySend(), !isLoading, !waitsForAnswer, details != nil else { return }
        guard let edit = draft.edit else { showsInvalid = true; return }
        showsInvalid = false
        write.clear()
        reviewed = false
        preview = nil
        detailsFailed = false
        isReviewing = true
        await requestPreview(edit: edit, after: nil)
    }

    func more() async {
        guard context.isCurrent(), !isRetired, !isLoading, !waitsForAnswer, let preview,
              preview.nextOffset != nil else { return }
        await requestPreview(edit: preview.edit, after: preview)
    }

    func backToEdit() {
        guard context.isCurrent(), !isLoading, !waitsForAnswer, !isRetired else { return }
        preview = nil
        problem = nil
        detailsFailed = false
        reviewed = false
        isReviewing = false
        write.clear()
    }

    func confirm() async {
        guard let confirmation else {
            if preview.map({ $0.expiresAt <= Date() }) == true {
                problem = .init(.conflict)
                detailsFailed = true
            }
            return
        }
        let original = binding
        await write.send(confirmation)
        guard binding == original, context.isCurrent() else { return }
        note(write.problem)
        if write.problem != nil, !waitsForAnswer { invalidateReview() }
    }

    func retry() async {
        guard context.isCurrent(), !isRetired, maySend(), write.unconfirmedDraft != nil else { return }
        let original = binding
        await write.retry()
        guard binding == original, context.isCurrent() else { return }
        note(write.problem)
        if write.problem != nil, !waitsForAnswer { invalidateReview() }
    }

    private func requestPreview(edit: ShiftTemplateEdit, after previous: ShiftTemplatePreview?) async {
        let current = UUID()
        ticket = current
        isLoading = true
        problem = nil
        let answer = await context.managementAPI.previewShiftTemplate(
            context.scope,
            shift: id,
            edit: edit,
            after: previous
        )
        guard ticket == current, context.isCurrent(), !isRetired else { return }
        isLoading = false
        guard !Task.isCancelled else { return }
        switch answer {
        case let .success(value):
            if let previous {
                guard let combined = previous.appending(value) else {
                    detailsFailed = true
                    problem = .init(.conflict)
                    return
                }
                preview = combined
            } else {
                preview = value
            }
            detailsFailed = false
        case let .failure(failure):
            detailsFailed = previous != nil
            problem = failure
            note(failure)
        }
    }

    private func invalidateReview() {
        preview = nil
        reviewed = false
    }

    private func note(_ problem: APIProblem?) {
        guard context.isCurrent(), let problem else { return }
        if [.signedOut, .denied, .updateRequired].contains(problem.kind) {
            // A refusal is never permission to show old names or retry after this authority ended.
            retire()
            context.report(problem)
        }
    }

    func retire() {
        isRetired = true
        ticket = nil
        write.retire()
        details = nil
        preview = nil
        draft = ShiftTemplateDraft()
        problem = nil
        isLoading = false
        isReviewing = false
        reviewed = false
        detailsFailed = false
    }
}
