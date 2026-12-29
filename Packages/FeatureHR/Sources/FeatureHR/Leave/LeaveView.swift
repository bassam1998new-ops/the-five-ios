import CoreNetwork
import DesignSystem
import SwiftUI

public struct LeaveView: View {
    @State private var model: LeaveModel
    @State private var opened: UUID?
    @State private var isAsking = false

    public init(context: HRFeatureContext) {
        _model = State(initialValue: LeaveModel(context: context))
    }

    private var copy: LeaveCopy {
        LeaveCopy(language: model.context.language)
    }

    public var body: some View {
        ScrollView {
            VStack(spacing: CGFloat.five.space16) {
                balancesCard
                requestsCard
            }
            .padding(CGFloat.five.screenMargin)
        }
        .background(Color.five.canvas)
        .task { await model.load() }
        .refreshable { await model.load() }
        .navigationDestination(item: $opened) { id in
            LeaveRequestDetailView(model: model, id: id)
        }
        .sheet(isPresented: $isAsking) {
            LeaveRequestForm(model: model, onOpen: { opened = $0 })
        }
    }

    private var balancesCard: some View {
        EmployeeBoardCard(title: copy.text("balances.title"), symbol: "calendar") {
            Picker(copy.text("balances.year"), selection: yearSelection) {
                ForEach(model.yearChoices, id: \.self) { year in
                    Text(String(year)).tag(year)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("leave-year")
            LiveStateView(
                model.balances, language: model.context.language, retry: { await model.loadBalances() },
                content: { LeaveBalanceList(balances: $0.items, copy: copy, focusesRemaining: true) }
            )
            askButton
        }
    }

    private var yearSelection: Binding<Int> {
        Binding(get: { model.year }, set: { year in Task { await model.selectYear(year) } })
    }

    @ViewBuilder
    private var askButton: some View {
        if let types = model.types.value {
            if types.isEmpty {
                EmployeeNote(text: copy.text("types.none"))
            } else {
                FiveButton(copy.text("request.action"), systemName: "plus") { isAsking = true }
                    .accessibilityIdentifier("leave-request-open")
            }
        } else if let problem = model.types.problem {
            LiveProblemView(problem: problem, language: model.context.language) { await model.loadTypes() }
        }
    }

    private var requestsCard: some View {
        EmployeeBoardCard(title: copy.text("requests.title"), symbol: "tray") {
            Picker(copy.text("requests.filter"), selection: $model.filter) {
                Text(copy.text("requests.filter.all")).tag(LeaveStatus?.none)
                ForEach(LeaveStatus.allCases, id: \.self) { status in
                    Text(copy.status(status)).tag(LeaveStatus?.some(status))
                }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("leave-filter")
            .task(id: model.filter) { await model.loadMatching() }
            LiveStateView(
                model.listed, language: model.context.language, retry: { await model.loadRequests() },
                content: { _ in requestRows }
            )
        }
    }

    @ViewBuilder
    private var requestRows: some View {
        let requests = model.shownRequests
        if requests.isEmpty {
            EmployeeNote(text: copy.text(model.filter == nil ? "requests.empty" : "requests.emptyFiltered"))
        } else {
            VStack(spacing: CGFloat.five.space12) {
                ForEach(requests) { request in
                    LeaveRequestRow(request: request, copy: copy) { opened = request.id }
                    if request.id != requests.last?.id {
                        Divider()
                    }
                }
            }
        }
    }
}
