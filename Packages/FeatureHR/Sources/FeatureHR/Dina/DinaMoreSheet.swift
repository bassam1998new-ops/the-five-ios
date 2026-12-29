import DesignSystem
import SwiftUI

struct DinaMoreSheet: View {
    let model: DinaModel
    @Environment(\.dismiss) private var dismiss

    private var copy: DinaCopy { model.copy }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink {
                        DinaMemoryPage(context: model.context)
                            .navigationTitle(copy("memory.link"))
                    } label: {
                        Label(copy("memory.link"), systemImage: "brain")
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("dina-memory-link")
                    if model.context.can(.management(.automations)) {
                        NavigationLink {
                            AutomationsPage(context: model.context)
                                .navigationTitle(copy("automations.link"))
                        } label: {
                            Label(copy("automations.link"), systemImage: "bolt")
                                .frame(minHeight: 44)
                        }
                        .accessibilityIdentifier("dina-automations-link")
                    }
                }
                .disabled(model.isRetired)
                if let limits = model.chat.limits, !copy.allowance(limits).isEmpty {
                    Section(copy("usage.title")) {
                        ForEach(copy.allowance(limits), id: \.self) { line in
                            Text(line).accessibilityIdentifier("dina-allowance")
                        }
                    }
                }
                Section(copy("capabilities.title")) {
                    Text(copy("chat.availableHere"))
                    Text(copy("chat.historyTruth"))
                    Text(copy("files.attachmentNote"))
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .fiveInsetGroupedListStyle()
            .navigationTitle(copy("surface.more"))
            .accountInlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("chrome.close")) { dismiss() }
                        .accessibilityIdentifier("dina-more-close")
                }
            }
        }
    }
}
