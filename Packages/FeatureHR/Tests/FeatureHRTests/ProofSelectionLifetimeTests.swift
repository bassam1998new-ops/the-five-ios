@testable import CoreNetwork
@testable import FeatureHR
import Foundation
import Testing

private actor CountingProofMedia: ProofConverting {
    private(set) var calls = 0

    func jpeg(at _: URL) async -> Result<Data, ProofFault> {
        calls += 1
        return .success(Data([1]))
    }

    func mp4(at _: URL, using _: ProofFileLease) async -> Result<Data, ProofFault> {
        calls += 1
        return .success(Data([1]))
    }
}

private actor HeldProofConversion: ProofConverting {
    private var waiting: CheckedContinuation<Void, Never>?
    private var released = false

    func jpeg(at _: URL) async -> Result<Data, ProofFault> {
        await withCheckedContinuation { continuation in
            if released { continuation.resume() } else { waiting = continuation }
        }
        return .success(Data([1]))
    }

    func mp4(at url: URL, using _: ProofFileLease) async -> Result<Data, ProofFault> {
        await jpeg(at: url)
    }

    func waitForArrival() async -> Bool {
        for _ in 0 ..< 200 {
            if waiting != nil { return true }
            if Task.isCancelled { return false }
            try? await Task.sleep(for: .milliseconds(25))
        }
        return false
    }

    func release() {
        released = true
        let waiter = waiting
        waiting = nil
        waiter?.resume()
    }
}

@MainActor
private final class CurrentProofRow {
    var value: AttendanceCorrection

    init(_ value: AttendanceCorrection) {
        self.value = value
    }
}

@MainActor
@Suite("Original attendance proof presentation")
struct ProofSelectionLifetimeTests {
    private func row(
        _ original: AttendanceCorrection, askedAt: String, id: UUID? = nil
    ) throws -> AttendanceCorrection {
        let request = try EvidenceRequest(
            status: "open", note: "Synthetic selected proof request",
            proof: ["photo", "workplace_photo"], received: [], askedAt: askedAt, answeredAt: nil
        )
        return AttendanceCorrection(
            id: id ?? original.id, kind: original.kind, day: original.day, time: original.time,
            status: .pending, reason: original.reason, question: request.note, evidence: request,
            decisionNote: nil, createdAt: original.createdAt
        )
    }

    private func model(
        _ context: HRFeatureContext, row: CurrentProofRow, media: any ProofConverting,
        selections: ProofSelectionOwner
    ) -> CorrectionProofModel {
        CorrectionProofModel(
            context: context, correction: row.value.id, askedAt: row.value.evidence?.askedAt, media: media,
            selections: selections, current: { row.value }, reload: {}
        )
    }

    private func input(_ ticket: ProofSelection) throws -> SelectedProofInput {
        try PrivateProofCopies.owner.store(Data([1, 2, 3]), extension: "jpg", for: ticket.files)
    }

    @Test func aLatePhotoCannotBeAttributedToAWorkplacePhotoOnAnotherCorrection() async throws {
        let page = try await EmployeePage(.employee, including: [.correctionProof])
        let context = try page.context
        let rows = try await context.api.myCorrections(context.scope).get()
        let seed = try #require(rows.first)
        let first = try CurrentProofRow(row(seed, askedAt: "2026-12-29T09:00:00Z"))
        let second = try CurrentProofRow(row(seed, askedAt: "2026-12-29T09:00:00Z", id: UUID()))
        let owner = ProofSelectionOwner()
        let media = CountingProofMedia()
        let original = model(context, row: first, media: media, selections: owner)
        let replacement = model(context, row: second, media: media, selections: owner)
        let old = try #require(original.beginSelection(.photo, source: .photos))
        #expect(original.isBusy && replacement.isBlocked)
        #expect(replacement.beginSelection(.workplacePhoto, source: .files) == nil)
        try #require(original.claim(old))
        let oldInput = try input(old)
        original.invalidatePresentation()
        #expect(!FileManager.default.fileExists(atPath: oldInput.url.path))
        let fresh = try #require(replacement.beginSelection(.workplacePhoto, source: .files))
        try #require(replacement.claim(fresh))
        let freshInput = try input(fresh)
        defer { replacement.invalidatePresentation() }

        let before = await page.server.requests
        original.presentationEnded(old)
        await original.choose(.success(oldInput), for: old)
        // Even if the old callback were delivered through the replacement view, its ticket is A.
        await replacement.choose(.success(oldInput), for: old)
        #expect(replacement.selection == fresh && fresh.kind == .workplacePhoto)
        #expect(old.correction != fresh.correction && old.id != fresh.id)
        #expect(FileManager.default.fileExists(atPath: freshInput.url.path))
        #expect(await media.calls == 0)
        #expect(await page.server.requests == before)
    }

    @Test func aSecondSameKindCameraPresentationDoesNotAcceptTheFirstPermissionOrChoice() async throws {
        let page = try await EmployeePage(.employee, including: [.correctionProof])
        let media = CountingProofMedia()
        let attendance = try MyAttendanceModel(context: page.context, media: media)
        await attendance.loadCorrections()
        let id = try #require(attendance.corrections.value?.first { $0.evidence?.missing.contains(.photo) == true }?.id)
        let proof = attendance.proof(for: id)
        let old = try #require(proof.beginSelection(.photo, source: .camera))
        #expect(proof.isBusy && proof.beginSelection(.photo, source: .camera) == nil)
        proof.presentationEnded(old)
        let fresh = try #require(proof.beginSelection(.photo, source: .camera))
        #expect(old.id != fresh.id && old.kind == fresh.kind && old.correction == fresh.correction)
        proof.cameraRefused(old)
        #expect(!proof.claim(old) && proof.selection == fresh)
        await proof.choose(.failure(.unreadable), for: old)
        #expect(proof.selection == fresh)
        try #require(proof.claim(fresh))
        let file = try input(fresh)
        await proof.choose(.success(file), for: fresh)
        #expect(attendance.corrections.value?.first { $0.id == id }?.evidence?.received == [.photo])
        let sent = await page.server.requests
        #expect(sent.filter { $0.hasSuffix("/evidence") }.count == 1)
        #expect(sent.filter { $0.hasSuffix("/finish") }.count == 1)
        #expect(await media.calls == 1)
        #expect(!FileManager.default.fileExists(atPath: file.url.path))
    }

    @Test func newAskedAtRetiresTheExactOldConverterAndDoesNotCleanTheNewInput() async throws {
        let page = try await EmployeePage(.employee, including: [.correctionProof])
        let context = try page.context
        let rows = try await context.api.myCorrections(context.scope).get()
        let seed = try #require(rows.first)
        let current = try CurrentProofRow(row(seed, askedAt: "2026-12-29T09:00:00Z"))
        let selections = ProofSelectionOwner()
        let held = HeldProofConversion()
        let original = model(context, row: current, media: held, selections: selections)
        let old = try #require(original.beginSelection(.photo, source: .photos))
        try #require(original.claim(old))
        let oldInput = try input(old)
        let before = await page.server.requests
        let running = Task { await original.choose(.success(oldInput), for: old) }
        defer {
            original.retire()
            running.cancel()
            Task { await held.release() }
        }
        try #require(await held.waitForArrival())

        current.value = try row(seed, askedAt: "2026-12-29T09:01:00Z")
        original.retire()
        let replacement = model(context, row: current, media: CountingProofMedia(), selections: selections)
        let fresh = try #require(replacement.beginSelection(.photo, source: .files))
        try #require(replacement.claim(fresh))
        let freshInput = try input(fresh)
        defer { replacement.invalidatePresentation() }
        await held.release()
        await running.value
        #expect(old.askedAt != fresh.askedAt && old.correction == fresh.correction)
        #expect(!PrivateProofCopies.owner.isCurrent(old.files))
        #expect(!FileManager.default.fileExists(atPath: oldInput.url.path))
        #expect(replacement.selection == fresh && FileManager.default.fileExists(atPath: freshInput.url.path))
        #expect(await page.server.requests == before)
    }

    @Test func evenASameRecordRefreshCannotResurrectAnUnclaimedPicker() async throws {
        let page = try await EmployeePage(.employee, including: [.correctionProof])
        let attendance = try MyAttendanceModel(context: page.context)
        await attendance.loadCorrections()
        let id = try #require(attendance.corrections.value?.first { $0.evidence?.missing.contains(.photo) == true }?.id)
        let proof = attendance.proof(for: id)
        let old = try #require(proof.beginSelection(.photo, source: .photos))
        await attendance.loadCorrections()
        #expect(proof.selection == nil && !proof.admits(old))
        let next = try #require(proof.beginSelection(.photo, source: .photos))
        defer { proof.presentationEnded(next) }
        #expect(old.askedAt == next.askedAt && old.id != next.id)
        #expect(!proof.claim(old))
        proof.presentationEnded(old)
        #expect(proof.selection == next)
    }
}
