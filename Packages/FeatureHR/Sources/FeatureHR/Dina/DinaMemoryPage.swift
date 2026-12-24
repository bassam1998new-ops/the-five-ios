import CoreNetwork
import DesignSystem
import SwiftUI

struct DinaMemoryPage: View {
    @State private var model: DinaMemoryModel
    @State private var confirmsAdd = false
    @State private var forgetting: DinaMemory?

    init(context: HRFeatureContext) {
        _model = State(initialValue: DinaMemoryModel(context: context))
    }

    private var copy: DinaCopy {
        model.copy
    }

    var body: some View {
        List {
            addition
            memories
        }
        .task { await model.load() }
        .refreshable { await model.load() }
        .confirmationDialog(copy("memory.add.title"), isPresented: $confirmsAdd, titleVisibility: .visible) {
            Button(copy("memory.add")) { Task { await model.add() } }
                .accessibilityIdentifier("dina-memory-add-confirm")
            Button(copy("cancel"), role: .cancel) {}
        } message: {
            Text(model.text)
        }
        .confirmationDialog(
            copy("memory.forget.title"), isPresented: isForgetting, titleVisibility: .visible, presenting: forgetting
        ) { memory in
            Button(copy("memory.forget"), role: .destructive) { Task { await model.forget(memory) } }
                .accessibilityIdentifier("dina-memory-forget-confirm")
            Button(copy("keep"), role: .cancel) {}
        } message: { memory in
            Text("\(memory.text)\n\(copy("memory.forget.body"))")
        }
    }

    private var isForgetting: Binding<Bool> {
        Binding(get: { forgetting != nil }, set: {
            if !$0 {
                forgetting = nil
            }
        })
    }

    private var addition: some View {
        Section {
            TextField(copy("memory.placeholder"), text: $model.draft, axis: .vertical)
                .lineLimit(1 ... 6)
                .disabled(model.addition.unconfirmedDraft != nil)
                .accessibilityLabel(copy("memory.new"))
                .accessibilityIdentifier("dina-memory-input")
            Button {
                confirmsAdd = true
            } label: {
                Label(copy("memory.add"), systemImage: "plus")
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
            .disabled(!model.canAdd)
            .accessibilityIdentifier("dina-memory-add")
            LiveWriteNotice(model.addition, language: copy.language) { _ in }
        } footer: {
            Text(copy("memory.lead"))
        }
    }

    private var memories: some View {
        Section {
            if let notice = model.notice {
                Label(notice, systemImage: "checkmark.circle")
                    .accessibilityIdentifier("dina-memory-notice")
            }
            LiveWriteNotice(model.removal, language: copy.language) { _ in }
            RecordRows(load: model.memories, language: copy.language, retry: model.load) { all in
                if all.isEmpty {
                    Text(copy("memory.empty"))
                        .foregroundStyle(Color.five.inkSecondary)
                        .accessibilityIdentifier("dina-memory-empty")
                }
                ForEach(all) { row($0) }
            }
        }
    }

    private func row(_ memory: DinaMemory) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(memory.text)
                .font(Font.five.body)
                .foregroundStyle(Color.five.ink)
            Text("\(copy.kind(memory.kind)) · \(copy(memory.owner == .company ? "memory.company" : "memory.personal"))")
            Text(copy.filled("memory.expires", copy.instant(memory.expiresAt)))
            if memory.owner == .company {
                Text(copy("memory.company.note"))
            } else if model.removal.unconfirmedDraft == nil {
                Button(copy("memory.forget"), role: .destructive) { forgetting = memory }
                    .buttonStyle(.borderless)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .accessibilityIdentifier("dina-memory-forget")
            }
        }
        .font(Font.five.secondary)
        .foregroundStyle(Color.five.inkSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}
