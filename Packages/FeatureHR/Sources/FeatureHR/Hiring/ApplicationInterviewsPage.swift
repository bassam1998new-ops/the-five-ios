import CoreNetwork
import DesignSystem
import SwiftUI

/// History for the exact role application. No global interviews or standalone bookings are mixed in.
struct ApplicationInterviewsPage: View {
    let model: ApplicationInterviewsModel
    let language: FiveAppLanguage
    @Environment(\.scenePhase) private var scenePhase
    @State private var selected: UUID?
    @State private var displayOwner = UUID()
    @State private var isVisible = false

    private var copy: HiringCopy { HiringCopy(language: language) }

    var body: some View {
        List {
            if model.hasRetired {
                LiveProblemView(problem: APIProblem(.denied), language: language, retry: model.load)
            } else {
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
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
        .navigationTitle(copy("interviews.title"))
        .onAppear { isVisible = true }
        .task(id: isVisible && scenePhase != .background) {
            if isVisible, scenePhase != .background {
                await model.activate(owner: displayOwner)
            } else {
                model.deactivate(owner: displayOwner)
            }
        }
        .refreshable { await model.load() }
        .onDisappear {
            isVisible = false
            model.deactivate(owner: displayOwner)
        }
        .navigationDestination(item: $selected) { id in
            ApplicationInterviewDetailPage(model: model, id: id, language: language)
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
            if model.hasUnloadedIntent {
                HiringNote(copy("applicationInterview.unloaded"), symbol: "exclamationmark.circle")
                    .accessibilityIdentifier("application-interview-unloaded")
            }
        }
        if snapshot.total == 0 {
            Section {
                HiringNote(copy("applicationInterview.empty"), symbol: "calendar")
                    .accessibilityIdentifier("application-interviews-empty")
            }
        } else {
            Section {
                ForEach(snapshot.rows) { row in
                    Button {
                        selected = row.id
                    } label: {
                        HiringRowText(title: row.title ?? copy.kind(row.kind), lines: [
                            copy.when(row.startsAt), copy.status(row.status), row.roleTitle,
                            model.intent(row.id)?.isLocked == true ? copy("applicationInterview.pendingRow") : nil,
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
                    if snapshot.hasMore {
                        Button(copy(model.isLoadingMore ? "list.loadingMore" : "list.more")) {
                            Task { await model.more() }
                        }
                        .disabled(model.isLoadingMore)
                        .frame(minHeight: CGFloat.five.minTapTarget)
                        .accessibilityIdentifier("application-interviews-more")
                    }
                }
            }
        }
    }
}
