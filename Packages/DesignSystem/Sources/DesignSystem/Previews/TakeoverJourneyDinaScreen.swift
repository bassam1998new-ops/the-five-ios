#if DEBUG
import SwiftUI

/// Review-only Dina tab; the journey coordinator owns the real synthetic leave routes.
public struct TakeoverJourneyDinaScreen: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var conversation = TakeoverJourneyDinaConversation()
    @State private var draft = ""
    @FocusState private var editorFocused: Bool
    private let appearance: ColorScheme
    private let arabic: Bool
    private let onViewLeave: () -> Void
    private let onRequestLeave: () -> Void

    public init(
        appearance: ColorScheme = .light,
        arabic: Bool = false,
        onViewLeave: @escaping () -> Void,
        onRequestLeave: @escaping () -> Void
    ) {
        self.appearance = appearance
        self.arabic = arabic
        self.onViewLeave = onViewLeave
        self.onRequestLeave = onRequestLeave
    }

    private typealias Destination = TakeoverJourneyDinaConversation.Destination

    public var body: some View {
        // The editor owns a separate, nonshrinking lane. Only the message scroll
        // region may yield height when the native keyboard changes the safe area.
        VStack(spacing: 0) {
            messageScroll
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            composer
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            Color.five.canvas.ignoresSafeArea()
        }
        .navigationTitle(Text(localized("Dina", "دينا")))
        #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
        #endif
            .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
            .environment(\.locale, Locale(identifier: arabic ? "ar_SA" : "en_US"))
            .preferredColorScheme(appearance)
    }

    private var messageScroll: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: CGFloat.five.space24) {
                    intro
                    if conversation.turns.isEmpty, !canSend {
                        quickPrompts
                    }
                    ForEach(conversation.turns) { turn in
                        conversationTurn(turn)
                            .transition(messageTransition)
                    }
                    Color.clear
                        .frame(height: 1)
                        .id("dina-conversation-bottom")
                        .accessibilityHidden(true)
                }
                .padding(CGFloat.five.screenMargin)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .clipped()
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: conversation.turns.count) { _, _ in
                // Only explicit local sends move the view to the new message.
                if reduceMotion {
                    proxy.scrollTo("dina-conversation-bottom", anchor: .bottom)
                } else {
                    withAnimation(feedbackAnimation) {
                        proxy.scrollTo("dina-conversation-bottom", anchor: .bottom)
                    }
                }
            }
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space16) {
            HStack(alignment: .center, spacing: CGFloat.five.space8) {
                Image(systemName: "info.circle")
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityHidden(true)
                Text(localized("Local preview · no AI connected", "معاينة محلية · لا يوجد اتصال بالذكاء الاصطناعي"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
            }
            .accessibilityElement(children: .combine)
            HStack(alignment: .top, spacing: CGFloat.five.space12) {
                DinaOrb(size: .inline)
                VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                    Text(localized("How can I help?", "كيف أساعدك؟"))
                        .font(Font.five.title3)
                        .foregroundStyle(Color.five.ink)
                    Text(localized(
                        "Choose a shortcut to open your sample leave pages. Nothing is sent to a service.",
                        "اختر اختصاراً لفتح صفحات الإجازات التجريبية. لن يتم إرسال أي شيء إلى خدمة خارجية."
                    ))
                    .font(Font.five.body)
                    .foregroundStyle(Color.five.ink)
                }
            }
        }
    }

    private var quickPrompts: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
            Text(localized("Try a message", "جرّب رسالة"))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: CGFloat.five.space8) {
                    quickPrompt(.leave)
                    quickPrompt(.request)
                }
                .fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                    quickPrompt(.leave)
                    quickPrompt(.request)
                }
            }
        }
    }

    private func quickPrompt(_ destination: Destination) -> some View {
        Button {
            // Selecting a suggestion only fills the draft; the user must send it explicitly.
            guard !canSend else { return }
            draft = TakeoverJourneyDinaConversation.prompt(destination, arabic: arabic)
            editorFocused = true
            FiveHaptic.tabSwitch.play()
        } label: {
            Text(TakeoverJourneyDinaConversation.prompt(destination, arabic: arabic))
                .font(Font.five.body)
                .foregroundStyle(Color.five.ink)
                .padding(.horizontal, CGFloat.five.space12)
                .padding(.vertical, CGFloat.five.space8)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .background(Color.five.surface, in: Capsule())
                .overlay { Capsule().strokeBorder(Color.five.hairline, lineWidth: 1) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(destination == .leave ? "journey-dina-prompt-leave" : "journey-dina-prompt-request")
    }

    private func conversationTurn(_ turn: TakeoverJourneyDinaConversation.Turn) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space16) {
            DinaMessage(role: .user, text: turn.text)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Text("\(localized("You", "أنت")): \(turn.text)"))

            HStack(alignment: .top, spacing: CGFloat.five.space12) {
                DinaOrb(size: .inline)
                VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                    Text(localized("Local preview", "معاينة محلية"))
                        .font(Font.five.caption)
                        .foregroundStyle(Color.five.inkSecondary)
                    Text(reply(for: turn.destination))
                        .font(Font.five.body)
                        .foregroundStyle(Color.five.ink)
                    if let destination = turn.destination {
                        routeLink(destination)
                    } else {
                        VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                            routeLink(.leave)
                            routeLink(.request)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .contain)
    }

    private func reply(for destination: Destination?) -> String {
        switch destination {
        case .leave:
            localized(
                "Your local leave list is ready to open. It contains only sample records.",
                "قائمة إجازاتك التجريبية جاهزة للفتح. تحتوي على سجلات معاينة فقط."
            )
        case .request:
            localized(
                "Open the same local leave form to prepare a draft. No request has been submitted.",
                "افتح نموذج الإجازة التجريبي لإعداد مسودة. لم يتم إرسال أي طلب."
            )
        case nil:
            localized(
                "This preview has no AI service. I can only link to the two sample leave pages below.",
                "لا يوجد اتصال بخدمة ذكاء اصطناعي في هذه المعاينة. يمكن فتح صفحتَي الإجازات أدناه فقط."
            )
        }
    }

    private func routeLink(_ destination: Destination) -> some View {
        Button {
            editorFocused = false
            switch destination {
            case .leave: onViewLeave()
            case .request: onRequestLeave()
            }
        } label: {
            HStack(spacing: CGFloat.five.space8) {
                Text(destination == .leave
                    ? localized("Open my leave", "افتح إجازاتي")
                    : localized("Open request form", "افتح نموذج الطلب"))
                    .font(Font.five.rowTitle)
                Image(systemName: "chevron.forward")
                    .font(Font.five.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
        }
        .buttonStyle(.bordered)
        .tint(Color.five.ink)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier(destination == .leave ? "journey-dina-leave" : "journey-dina-request")
    }

    private var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var composer: some View {
        HStack(alignment: .bottom, spacing: CGFloat.five.space8) {
            messageEditor

            Button {
                sendDraft()
            } label: {
                Image(systemName: "arrow.up")
                    .font(Font.five.headline)
                    .foregroundStyle(canSend ? Color.five.onPrimaryAction : Color.five.inkTertiary)
                    .frame(width: CGFloat.five.minTapTarget, height: CGFloat.five.minTapTarget)
                    .background(canSend ? Color.five.primaryAction : Color.five.controlFill, in: Circle())
                    .accessibilityHidden(true)
            }
            .buttonStyle(FivePressStyle())
            .disabled(!canSend)
            .accessibilityLabel(localized("Send", "إرسال"))
            .accessibilityAddTraits(.isButton)
            .accessibilityIdentifier("journey-dina-send")
        }
        .padding(.horizontal, CGFloat.five.space12)
        .padding(.vertical, CGFloat.five.space8)
        .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.card))
        .overlay {
            FiveRadius.continuous(FiveRadius.card).strokeBorder(Color.five.hairline, lineWidth: 1)
        }
        .padding(.horizontal, CGFloat.five.screenMargin)
        .padding(.vertical, CGFloat.five.space8)
        .background(Color.five.canvas)
    }

    private var messageEditor: some View {
        // A collapsed, empty vertical TextField can report a 1pt native
        // text area after send. Size the actual scrolling TextEditor with a
        // non-rendered text mirror, not an outer frame around a zero-height field.
        // Include a zero-width trailing character to measure a final blank line.
        Text(draft.isEmpty ? " " : draft + "\u{200B}")
            .font(Font.five.body)
            .lineLimit(1 ... 5)
            .padding(.horizontal, 5)
            .padding(.vertical, CGFloat.five.space8)
            .fixedSize(horizontal: false, vertical: true)
            .opacity(0)
            .accessibilityHidden(true)
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget, alignment: .leading)
            .overlay(alignment: .topLeading) {
                ZStack(alignment: .topLeading) {
                    TextEditor(text: $draft)
                        .font(Font.five.body)
                        .foregroundStyle(Color.five.ink)
                        .scrollContentBackground(.hidden)
                        .scrollDismissesKeyboard(.never)
                        .focused($editorFocused)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel(localized("Message", "الرسالة"))
                        .accessibilityIdentifier("journey-dina-draft")
                    if draft.isEmpty {
                        Text(localized("Write a message.", "اكتب رسالة."))
                            .font(Font.five.body)
                            .foregroundStyle(Color.five.inkSecondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, CGFloat.five.space8)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            }
    }

    private var feedbackAnimation: Animation {
        .easeOut(duration: FiveMotion.streamDoneDuration)
    }

    private var messageTransition: AnyTransition {
        reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8))
    }

    private func sendDraft() {
        // A send acknowledges an actual local state change, never a fake AI completion.
        let submitted = draft
        let accepted = withAnimation(feedbackAnimation) {
            conversation.submit(submitted)
        }
        if accepted {
            // Clearing a focused editor must not animate its native text layout
            // or dismiss the keyboard. Only the inserted conversation turn moves.
            draft = ""
            FiveHaptic.glassPress.play()
        }
    }

    private func localized(_ en: String, _ ar: String) -> String {
        arabic ? ar : en
    }
}
#endif
