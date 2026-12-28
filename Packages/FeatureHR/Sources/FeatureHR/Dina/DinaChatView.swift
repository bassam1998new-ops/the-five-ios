import CoreNetwork
import DesignSystem
import SwiftUI

struct DinaChatView: View {
    @Bindable var model: DinaChatModel
    let keyboardOpen: Bool

    @State private var resending: DinaChatModel.Entry?
    @State private var following = DinaScrollFollow()
    @FocusState private var focused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var copy: DinaCopy { model.copy }
    private let scrollSpace = "dina-transcript"
    private let bottom = "dina-transcript-end"

    var body: some View {
        GeometryReader { viewport in
            let height = viewport.size.height
            ScrollViewReader { proxy in
                ScrollView {
                    transcript(width: max(1, viewport.size.width - 32), height: viewport.size.height)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .onGeometryChange(for: DinaScrollReading.self) { content in
                            DinaScrollReading(
                                top: content.frame(in: .named("dina-transcript")).minY,
                                height: content.size.height,
                                viewport: height
                            )
                        } action: { reading in
                            following.observe(reading)
                        }
                }
                .coordinateSpace(name: scrollSpace)
                .scrollDismissesKeyboard(.interactively)
                .simultaneousGesture(
                    DragGesture(minimumDistance: 12)
                        .onChanged { _ in following.manualScroll() }
                        .onEnded { _ in following.endManualScroll() }
                )
                .onChange(of: model.entries.last?.id) {
                    following.reset()
                    proxy.scrollTo(bottom, anchor: .bottom)
                }
                .onChange(of: model.entries.last?.text) {
                    if following.followsLatest {
                        proxy.scrollTo(bottom, anchor: .bottom)
                    }
                }
                .onChange(of: keyboardOpen) {
                    if following.followsLatest {
                        proxy.scrollTo(bottom, anchor: .bottom)
                    }
                }
                .overlay(alignment: .bottom) {
                    if following.showsJump, !model.entries.isEmpty {
                        jump(proxy)
                            .padding(.bottom, 8)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            DinaChatComposer(model: model, focused: $focused) {
                following.jump()
            }
        }
        .onChange(of: model.announcement) {
            if let text = model.announcement?.text {
                AccessibilityNotification.Announcement(text).post()
            }
        }
        .onChange(of: model.isRetired) {
            if model.isRetired {
                resending = nil
                focused = false
                following.reset()
            }
        }
        .confirmationDialog(
            copy("chat.retry.title"), isPresented: Binding(
                get: { resending != nil }, set: { if !$0 { resending = nil } }
            ), titleVisibility: .visible, presenting: resending
        ) { entry in
            Button(copy("chat.retry.confirm")) {
                following.jump()
                Task { await model.sendAgain(entry) }
            }
            .disabled(!model.canSendAgain(entry))
            Button(copy("cancel"), role: .cancel) {}
        } message: { _ in
            Text(copy("chat.retry.body"))
        }
    }

    private func transcript(width: CGFloat, height: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            if model.entries.isEmpty {
                opening(height: height)
            }
            ForEach(model.entries) { entry in
                DinaBubbleView(
                    entry: entry, copy: copy, availableWidth: width, canSendAgain: model.canSendAgain(entry),
                    copyCurrent: { model.copyableText(entry) },
                    sendAgain: { resending = entry }
                )
                .id(entry.id)
            }
            if model.historyBound {
                Text(copy("history.bound"))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Color.clear.frame(height: 1).id(bottom).accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func opening(height: CGFloat) -> some View {
        if model.history.isLoading || model.history.problem != nil {
            LiveStateView(model.history, language: copy.language, retry: model.reloadHistory) { _ in EmptyView() }
        } else if model.conversationID != nil {
            Text(copy("history.empty"))
                .font(.body)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("dina-chat-empty")
        } else if !model.isRetired {
            let compact = keyboardOpen || height < 420
            DinaHomeHero(copy: copy, compact: compact, canChooseStarter: model.canChooseStarter) { starter in
                following.jump()
                Task { await model.chooseStarter(starter) }
            }
            .padding(.top, compact ? 16 : min(116, max(24, height * 0.14)))
        }
    }

    private func jump(_ proxy: ScrollViewProxy) -> some View {
        Button {
            following.jump()
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) {
                proxy.scrollTo(bottom, anchor: .bottom)
            }
        } label: {
            Label(copy("chat.jump"), systemImage: "arrow.down")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(Color.primary)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .fiveGlass(in: Capsule(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("dina-jump-latest")
    }
}

struct DinaChatComposer: View {
    @Bindable var model: DinaChatModel
    @FocusState.Binding var focused: Bool
    let willSend: () -> Void

    private var copy: DinaCopy { model.copy }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if model.limits?.isReached == true, let limits = model.limits {
                ForEach(copy.allowance(limits), id: \.self) { line in
                    Text(line)
                        .font(.footnote)
                        .foregroundStyle(Color.five.destructive)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("dina-allowance")
                }
            }
            if model.isTooLong {
                Text(copy("composer.tooLong"))
                    .font(.footnote)
                    .foregroundStyle(Color.five.destructive)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .bottom, spacing: 6) {
                TextField(copy("composer.placeholder"), text: $model.draft, axis: .vertical)
                    .lineLimit(1 ... 5)
                    .font(.body)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
                    .disabled(model.isRetired)
                    .accessibilityIdentifier("dina-input")
                if model.isAnswering {
                    action("stop.fill", label: copy("composer.stop"), identifier: "dina-stop", enabled: true) {
                        Task { await model.stop() }
                    }
                } else if !model.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    action("arrow.up", label: copy("composer.send"), identifier: "dina-send", enabled: model.canSend) {
                        willSend()
                        Task { await model.send() }
                    }
                }
            }
            .padding(5)
            .frame(minHeight: 54)
            .fiveGlass(in: RoundedRectangle(cornerRadius: 27), interactive: true)
            // The standalone stream does not expose live tool data or change receipts.
            // Keep that limitation close to sending rather than dressing a general answer up as HR facts.
            Text(copy("chat.availableHere"))
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("dina-footnote")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
    }

    private func action(
        _ symbol: String, label: String, identifier: String, enabled: Bool, perform: @escaping () -> Void
    ) -> some View {
        Button(action: perform) {
            Image(systemName: symbol)
                .font(.headline.weight(.semibold))
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(enabled ? Color.black : Color.gray, in: Circle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}
