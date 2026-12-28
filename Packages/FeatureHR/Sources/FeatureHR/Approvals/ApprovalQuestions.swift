import CoreAuth
import CoreNetwork
import Foundation

/// HR's question: the words, and for a correction what the employee should send.
struct AskDraft: Equatable, Sendable {
    let note: String
    let proof: [ProofKind]
}

extension ApprovalsModel {
    typealias Ask = SafeWrite<AskDraft, UUID>

    static func askLength(_ kind: ApprovalItem.Kind) -> ClosedRange<Int> {
        kind == .leave ? 1 ... LeaveMessage.limit : EvidenceRequest.noteLength
    }

    static func isReady(_ kind: ApprovalItem.Kind, note: String, proof: [ProofKind]) -> Bool {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        return askLength(kind).contains(text.utf16.count) && (kind == .leave || !proof.isEmpty)
    }

    /// Whoever may decide a request may ask about it. Does nothing while something on it is open.
    func ask(_ id: ApprovalItem.ID, note: String, proof: [ProofKind] = []) async {
        guard id.kind.canAsk, let item = currentItem(id), item.canDecide, Self.isReady(
                  id.kind,
                  note: note,
                  proof: proof
              ),
              !isOpen(id), !intents.isOpen(id)
        else { return }
        let write = asks[id] ?? makeAsk(id, row: item)
        asks[id] = write
        hold(item)
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        await write.send(AskDraft(note: text, proof: id.kind == .leave ? [] : proof))
        if write.isSaved {
            await asked(id)
        }
    }

    /// A decision or a question on this row still waits for its answer.
    func isOpen(_ id: ApprovalItem.ID) -> Bool {
        [writes[id]?.isSending, asks[id]?.isSending].contains(true)
            || writes[id]?.unconfirmedDraft != nil || asks[id]?.unconfirmedDraft != nil
    }

    func makeAsk(_ id: ApprovalItem.ID, row original: ApprovalItem?) -> Ask {
        Ask { [weak self] draft, key in
            guard let self, isCurrent() else { return .failure(APIProblem(.denied)) }
            let canStart = original.map { $0.canDecide && currentItem(id) == $0 } ?? false
            guard canStart || canRecoverOriginal(id) else { return .failure(APIProblem(.denied)) }
            let result = await intents.run(
                id, intent: .question(draft), proposedKey: key, canStart: canStart,
                send: { originalKey, retry in
                    if retry {
                        switch await Self.landed(draft, on: id, api: self.api, scope: self.scope) {
                        case let .success(receipt?): return .success(receipt)
                        case .success(nil): break
                        case let .failure(problem): return .failure(problem)
                        }
                    }
                    guard self.isCurrent() else { return .failure(APIProblem(.denied)) }
                    return await self.sendQuestion(id, draft, key: originalKey)
                }
            )
            if case let .failure(problem) = result, problem.kind != .savedEarlier {
                await askFailed(id, problem)
            }
            return result
        }
    }

    private func sendQuestion(_ id: ApprovalItem.ID, _ draft: AskDraft, key: UUID) async -> Result<UUID, APIProblem> {
        switch id.kind {
        case .leave:
            await api.askAboutLeave(scope, key: key, id: id.id, message: draft.note)
        case .attendance:
            await api.askForProof(scope, key: key, id: id.id, note: draft.note, proof: draft.proof)
        case .details, .service, .payslipQuestion:
            .failure(APIProblem(.invalid))
        }
    }

    /// Whether the server's records already show this question.
    private static func landed(
        _ draft: AskDraft, on id: ApprovalItem.ID, api: LiveAPI, scope: SessionScope
    ) async -> Result<UUID?, APIProblem> {
        switch id.kind {
        case .leave:
            await api.teamLeave(scope, status: nil).map { rows in
                let found = rows.contains { row in
                    guard case let .leave(request) = row, request.id == id.id else { return false }
                    return request.messages.last?.kind == .question && request.messages.last?.text == draft.note
                }
                return found ? id.id : nil
            }
        case .attendance:
            await api.approvalInbox(scope).map { rows in
                let found = rows.contains { row in
                    guard case let .correction(request) = row, request.id == id.id,
                          let evidence = request.evidence
                    else { return false }
                    return evidence.note == draft.note && Set(evidence.proof) == Set(draft.proof)
                }
                return found ? id.id : nil
            }
        case .details, .service, .payslipQuestion:
            .success(nil)
        }
    }
}
