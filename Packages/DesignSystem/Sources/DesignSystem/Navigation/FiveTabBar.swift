import SwiftUI

#if canImport(UIKit)
import UIKit
#endif

public struct FiveTabBar: View {
    @Bindable private var model: FiveTabBarModel
    private let arabic: Bool
    private let composerPlaceholder: String
    private let addLabel: String
    private let micLabel: String
    private let sendLabel: String
    private let onAdd: (() -> Void)?
    private let onMic: (() -> Void)?
    private let onSend: ((String) -> Bool)?
    @FocusState private var composerFocused: Bool

    public init(
        model: FiveTabBarModel,
        arabic: Bool = false,
        composerPlaceholder: String = "Ask Dina...",
        addLabel: String = "Add",
        micLabel: String = "Microphone",
        sendLabel: String = "Send",
        onAdd: (() -> Void)? = nil,
        onMic: (() -> Void)? = nil,
        onSend: ((String) -> Bool)? = nil
    ) {
        self.model = model
        self.arabic = arabic
        self.composerPlaceholder = composerPlaceholder
        self.addLabel = addLabel
        self.micLabel = micLabel
        self.sendLabel = sendLabel
        self.onAdd = onAdd
        self.onMic = onMic
        self.onSend = onSend
    }

    public var body: some View {
        Group {
            if model.isBarHidden {
                EmptyView()
            } else if model.showsComposer {
                composer
            } else {
                tabCapsule
            }
        }
        .frame(maxWidth: .infinity)
        .fiveAnimation(FiveMotion.barCompact, value: model.isCompact)
        .fiveAnimation(FiveMotion.tabSwitch, value: model.selectedTab)
        .fiveAnimation(FiveMotion.tabSwitch, value: model.showsComposer)
        .onChange(of: composerFocused) { _, focused in
            model.setComposerFocused(focused)
        }
        .onAppear {
            composerFocused = model.isComposerFocused
        }
        #if os(iOS)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
            model.setKeyboardVisible(true)
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            model.setKeyboardVisible(false)
        }
        #endif
    }

    private var composer: some View {
        DinaComposer(
            text: $model.composerText,
            isFocused: $composerFocused,
            placeholder: composerPlaceholder,
            addLabel: addLabel,
            micLabel: micLabel,
            sendLabel: sendLabel,
            onAdd: onAdd,
            onMic: onMic,
            onSend: onSend.map { accept in
                { model.submitComposer(using: accept) }
            }
        )
        .padding(.horizontal, CGFloat.five.screenMargin)
    }

    private var tabCapsule: some View {
        HStack(spacing: 0) {
            ForEach(Array(FiveTab.allCases.enumerated()), id: \.element.id) { index, tab in
                tabItem(tab, index: index + 1)
            }
        }
        .padding(6)
        .frame(height: model.barHeight)
        .fiveGlass(in: Capsule(), interactive: true)
        .fiveElevation(.floatingGlass)
        .padding(.horizontal, CGFloat.five.screenMargin)
        .padding(.bottom, CGFloat.five.bottomBarBottom)
        .accessibilityElement(children: .contain)
    }

    private func tabItem(_ tab: FiveTab, index: Int) -> some View {
        let selected = model.selectedTab == tab
        return Button {
            model.select(tab)
        } label: {
            VStack(spacing: 2) {
                tabIcon(tab, selected: selected)
                    .overlay(alignment: .topTrailing) {
                        if tab == .more, model.showsNotificationDot {
                            Circle()
                                .fill(Color.five.notificationDot)
                                .frame(width: 8, height: 8)
                                .overlay(Circle().strokeBorder(Color.five.surface, lineWidth: 1.5))
                                .offset(x: 6, y: -4)
                                .accessibilityHidden(true)
                        }
                    }
                if model.showsTabLabels {
                    Text(tab.title(arabic: arabic))
                        .font(Font.five.tabLabel)
                        .foregroundStyle(selected ? Color.five.ink : Color.five.inkSecondary)
                }
            }
            .frame(width: model.isCompact ? 64 : 96, height: model.isCompact ? 44 : 56)
            .background {
                if selected {
                    Capsule().fill(Color.five.activePill)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(tab.announcement(index: index, count: FiveTab.allCases.count, arabic: arabic))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private func tabIcon(_ tab: FiveTab, selected: Bool) -> some View {
        if tab == .dina {
            DinaOrb(size: .tab, thinking: false)
                .overlay {
                    if selected {
                        Circle()
                            .strokeBorder(Color.five.surface.opacity(0.9), lineWidth: 1)
                            .padding(-3)
                    }
                }
                .shadow(color: selected ? Color.five.brandMark.opacity(0.12) : .clear, radius: 14)
        } else {
            FiveSymbolImage(name: tab.symbolName)
                .font(.system(size: 24, weight: selected ? .medium : .regular))
                .foregroundStyle(selected ? Color.five.ink : Color.five.inkSecondary)
        }
    }
}
