import CoreNetwork
import DesignSystem
import SwiftUI

/// History for the exact role application. No global interviews or standalone bookings are mixed in.
struct ApplicationInterviewsPage: View {
    let model: ApplicationInterviewsModel
    let language: FiveAppLanguage
    @Environment(\.scenePhase) private var scenePhase
    @State private var selected: InterviewRoute?

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        List {
            ApplicationInterviewNotice(model: model, language: language)
            switch model.phase {
            case .idle, .loading:
                ProgressView(copy("applicationInterview.loading"))
                    .frame(maxWidth: .infinity, minHeight: 160)
                    .accessibilityIdentifier("application-interviews-loading")
            case let .failed(problem):
                LiveProblemView(problem: problem, language: language, retry: model.load)
            case let .current(snapshot):
                history(snapshot)
            }
        }
        .navigationTitle(copy("interviews.title"))
        .task(id: scenePhase) {
            if scenePhase == .active { await model.load() } else { model.pause() }
        }
        .refreshable { await model.load() }
        .onDisappear { if selected == nil { model.pause() } }
        .sheet(item: $selected) { route in
            ApplicationInterviewDetailPage(model: model, id: route.id, language: language)
        }
        .accessibilityIdentifier("application-interviews")
    }

    @ViewBuilder
    private func history(_ snapshot: ApplicationInterviewsModel.Snapshot) -> some View {
        Section {
            Text(snapshot.candidateName)
                .font(Font.five.headline)
                .accessibilityAddTraits(.isHeader)
            HiringNote(copy("applicationInterview.scope"))
        }
        if snapshot.rows.isEmpty {
            Section {
                HiringNote(copy("applicationInterview.empty"), symbol: "calendar")
                    .accessibilityIdentifier("application-interviews-empty")
            }
        } else {
            Section {
                ForEach(snapshot.rows) { row in
                    Button {
                        selected = InterviewRoute(id: row.id)
                    } label: {
                        HiringRowText(title: row.title ?? copy.kind(row.kind), lines: [
                            copy.when(row.startsAt), copy.status(row.status), row.roleTitle,
                        ])
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("application-interview-row-\(row.id.uuidString.lowercased())")
                }
                if snapshot.rows.count < snapshot.total {
                    HiringNote(copy.format(
                        "list.partial",
                        copy.number(snapshot.rows.count),
                        copy.number(snapshot.total)
                    ))
                    Button(copy(model.isLoadingMore ? "list.loadingMore" : "list.more")) {
                        Task { await model.more() }
                    }
                    .disabled(model.isLoadingMore || model.isChecking || model.write.isSending)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("application-interviews-more")
                }
            }
        }
    }

    private struct InterviewRoute: Identifiable {
        let id: UUID
    }
}

/// The notice never calls SafeWrite directly: retry must first prove the same current review.
struct ApplicationInterviewNotice: View {
    let model: ApplicationInterviewsModel
    let language: FiveAppLanguage

    private var copy: HiringCopy {
        HiringCopy(language: language)
    }

    var body: some View {
        if model.isChecking || model.write.isSending {
            Section {
                ProgressView(copy("applicationInterview.checking"))
                    .accessibilityIdentifier("application-interview-checking")
            }
        } else if model.write.unconfirmedDraft != nil {
            Section {
                HiringNote(copy("applicationInterview.unconfirmed"), symbol: "exclamationmark.circle")
                    .accessibilityIdentifier("application-interview-unconfirmed")
                if let notice = model.notice { text(notice) }
                Button(copy("recheck.action")) { Task { await model.retry() } }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .disabled(model.snapshot == nil || model.isLoadingMore)
                    .accessibilityIdentifier("application-interview-retry")
            }
        } else if let notice = model.notice {
            Section { text(notice) }
        } else if let problem = model.write.problem {
            Section {
                HiringNote(LiveCopy.title(problem, language: language))
                    .accessibilityIdentifier("application-interview-refused")
            }
        }
    }

    private func text(_ notice: ApplicationInterviewsModel.Notice) -> some View {
        let key = switch notice {
        case .confirmed: "applicationInterview.confirmed"
        case .earlierReceipt: "applicationInterview.earlier"
        case .changed: "applicationInterview.changed"
        case .observed: "applicationInterview.observed"
        case .unavailable: "applicationInterview.unavailable"
        }
        return HiringNote(copy(key))
            .accessibilityIdentifier("application-interview-notice")
    }
}
