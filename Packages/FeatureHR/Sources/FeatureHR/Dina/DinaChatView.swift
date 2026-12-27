import CoreNetwork
import DesignSystem
import SwiftUI

struct DinaChatView: View {
    @Bindable var model: DinaChatModel
    @State private var resending: DinaChatModel.Entry?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize

    private var copy: DinaCopy {
        model.copy
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                    opening
                    ForEach(model.entries) { entry in
                        DinaBubbleView(entry: entry, copy: copy, canSendAgain: model.canSendAgain(entry)) {
                            resending = entry
                        }
                        .id(entry.id)
                    }
                    if model.historyBound {
                        Text(copy("history.bound"))
                            .font(Font.five.secondary)
                            .foregroundStyle(Color.five.inkSecondary)
                    }
                    Text(copy("chat.historyTruth"))
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(copy("footnote"))
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("dina-footnote")
                }
                .padding(CGFloat.five.space16)
            }
            .onChange(of: model.entries.last?.text) {
                guard let last = model.entries.last?.id else { return }
                withAnimation(reduceMotion ? nil : .default) { proxy.scrollTo(last, anchor: .bottom) }
            }
        }
        .safeAreaInset(edge: .bottom) { composer }
        .onChange(of: model.announcement) {
            if let text = model.announcement?.text {
                AccessibilityNotification.Announcement(text).post()
            }
        }
        .task { await model.loadLimits() }
        .onChange(of: model.isRetired) {
            if model.isRetired { resending = nil }
        }
        .confirmationDialog(
            copy("chat.retry.title"), isPresented: Binding(
                get: { resending != nil }, set: { if !$0 { resending = nil } }
            ), titleVisibility: .visible, presenting: resending
        ) { entry in
            Button(copy("chat.retry.confirm")) { Task { await model.sendAgain(entry) } }
                .disabled(!model.canSendAgain(entry))
            Button(copy("cancel"), role: .cancel) {}
        } message: { _ in
            Text(copy("chat.retry.body"))
        }
    }

    @ViewBuilder
    private var opening: some View {
        if model.entries.isEmpty {
            if model.history.isLoading || model.history.problem != nil {
                LiveStateView(model.history, language: copy.language, retry: model.reloadHistory) { _ in
                    EmptyView()
                }
            } else {
                VStack(spacing: CGFloat.five.space16) {
                    DinaPortrait(.waving, size: 96)
                    Text(copy(model.history.value == nil ? "welcome" : "history.empty"))
                        .font(Font.five.body)
                        .foregroundStyle(Color.five.inkSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("dina-chat-empty")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, CGFloat.five.space20)
            }
        }
    }

    private var composer: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            if let limits = model.limits {
                ForEach(copy.allowance(limits), id: \.self) { line in
                    Text(line)
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("dina-allowance")
                }
            }
            if model.isTooLong {
                Text(copy("composer.tooLong"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.destructive)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if typeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                    field
                    action
                }
            } else {
                HStack(alignment: .bottom, spacing: CGFloat.five.space8) {
                    field
                    action
                }
            }
        }
        .padding(CGFloat.five.space12)
        .background(Color.five.surface)
    }

    private var field: some View {
        TextField(copy("composer.placeholder"), text: $model.draft, axis: .vertical)
            .lineLimit(1 ... 6)
            .textFieldStyle(.roundedBorder)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .disabled(model.isRetired)
            .accessibilityIdentifier("dina-input")
    }

    @ViewBuilder
    private var action: some View {
        if model.isAnswering {
            Button(copy("composer.stop")) {
                Task { await model.stop() }
            }
            .font(Font.five.button)
            .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
            .accessibilityIdentifier("dina-stop")
        } else {
            Button(copy("composer.send")) {
                Task { await model.send() }
            }
            .font(Font.five.button)
            .frame(minWidth: CGFloat.five.minTapTarget, minHeight: CGFloat.five.minTapTarget)
            .disabled(!model.canSend)
            .accessibilityIdentifier("dina-send")
        }
    }
}
