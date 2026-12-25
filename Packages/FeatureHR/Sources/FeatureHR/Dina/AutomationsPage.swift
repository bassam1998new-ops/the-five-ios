import CoreNetwork
import DesignSystem
import SwiftUI

struct AutomationsPage: View {
    @State private var model: AutomationsModel
    @State private var confirming: AutomationPause?

    init(context: HRFeatureContext) {
        _model = State(initialValue: AutomationsModel(context: context))
    }

    private var copy: DinaCopy {
        model.copy
    }

    var body: some View {
        List {
            if let done = model.done {
                Label(done, systemImage: "checkmark.circle")
                    .accessibilityIdentifier("automations-receipt")
            }
            LiveWriteNotice(model.change, language: copy.language) { _ in }
            Section {
                RecordRows(load: model.automations, language: copy.language, retry: model.load) { all in
                    if !all.canManage, !all.items.isEmpty {
                        Text(copy("automations.readOnly"))
                            .foregroundStyle(Color.five.inkSecondary)
                            .accessibilityIdentifier("automations-read-only")
                    }
                    if all.items.isEmpty {
                        Text(copy("automations.empty"))
                            .foregroundStyle(Color.five.inkSecondary)
                            .accessibilityIdentifier("automations-empty")
                    }
                    ForEach(all.items) { row($0) }
                }
            } footer: {
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text(copy("automations.turnOnElsewhere"))
                        .accessibilityIdentifier("automations-turn-on-elsewhere")
                    Text(copy("automations.zone"))
                }
            }
        }
        .task { await model.load() }
        .refreshable { await model.load() }
        .confirmationDialog(
            confirming.map { copy.filled("automations.pause.title", $0.name) } ?? "",
            isPresented: isConfirming, titleVisibility: .visible, presenting: confirming
        ) { change in
            Button(copy("automations.pause")) {
                Task { await model.pause(change) }
            }
            .accessibilityIdentifier("automations-confirm")
            Button(copy("cancel"), role: .cancel) {}
        } message: { change in
            Text(change.name)
        }
    }

    private var isConfirming: Binding<Bool> {
        Binding(get: { confirming != nil }, set: {
            if !$0 {
                confirming = nil
            }
        })
    }

    private func row(_ automation: DinaAutomation) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(automation.name)
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                Text(copy.state(automation.state))
                    .font(Font.five.secondary.weight(.semibold))
                if let trigger = copy.trigger(automation.trigger) {
                    Text(trigger)
                }
                if let last = automation.lastRunAt {
                    Text(copy.filled("automations.lastRun", copy.instant(last)))
                }
                if let result = copy.result(automation.lastRunStatus) {
                    Text(result)
                }
                if let next = automation.nextRunAt {
                    Text(copy.filled("automations.nextRun", copy.instant(next)))
                }
            }
            .foregroundStyle(Color.five.inkSecondary)
            .accessibilityElement(children: .combine)
            if model.canPause(automation) {
                Button(copy("automations.pause")) {
                    confirming = AutomationPause(id: automation.id, name: automation.name)
                }
                .buttonStyle(.borderless)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("automations-pause")
            }
        }
        .font(Font.five.secondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}
