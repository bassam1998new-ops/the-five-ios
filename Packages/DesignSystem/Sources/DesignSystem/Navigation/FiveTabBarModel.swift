import CoreGraphics
import Foundation
import Observation

public enum FiveTab: String, CaseIterable, Sendable, Identifiable {
    case home
    case dina
    case more

    public var id: String {
        rawValue
    }

    public func title(arabic: Bool) -> String {
        switch (self, arabic) {
        case (.home, false):
            "Home"
        case (.dina, false):
            "Dina"
        case (.more, false):
            "More"
        case (.home, true):
            "الرئيسية"
        case (.dina, true):
            "دينا"
        case (.more, true):
            "المزيد"
        }
    }

    public var symbolName: String {
        switch self {
        case .home:
            "house"
        case .dina:
            "dinaOrb"
        case .more:
            "circle.grid.2x2"
        }
    }

    public func announcement(index: Int, count: Int, arabic: Bool) -> String {
        if arabic {
            return "\(title(arabic: true))، علامة تبويب \(index) من \(count)"
        }
        return "\(title(arabic: false)), tab \(index) of \(count)"
    }
}

@MainActor
@Observable
public final class FiveTabBarModel {
    public var selectedTab: FiveTab
    public var isCompact: Bool
    public var isKeyboardVisible: Bool
    public var isComposerFocused: Bool
    public var composerText: String
    public var showsNotificationDot: Bool

    public init(
        selectedTab: FiveTab = .home,
        isCompact: Bool = false,
        isKeyboardVisible: Bool = false,
        isComposerFocused: Bool = false,
        composerText: String = "",
        showsNotificationDot: Bool = false
    ) {
        self.selectedTab = selectedTab
        self.isCompact = isCompact
        self.isKeyboardVisible = isKeyboardVisible
        self.isComposerFocused = isComposerFocused
        self.composerText = composerText
        self.showsNotificationDot = showsNotificationDot
    }

    public var showsComposer: Bool {
        selectedTab == .dina && isComposerFocused
    }

    public var isBarHidden: Bool {
        isKeyboardVisible && !showsComposer
    }

    public var canSend: Bool {
        !composerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    public var barHeight: CGFloat {
        isCompact ? 56 : CGFloat.five.bottomBarHeight
    }

    public var showsTabLabels: Bool {
        !isCompact
    }

    func submitComposer(using accept: (String) -> Bool) {
        let draft = composerText
        guard canSend, accept(draft), composerText == draft else {
            return
        }
        composerText = ""
        setComposerFocused(false)
    }

    public func select(_ tab: FiveTab) {
        selectedTab = tab
        if tab != .dina {
            isComposerFocused = false
        }
        FiveHaptic.tabSwitch.play()
    }

    public func setCompact(_ compact: Bool) {
        isCompact = compact
    }

    public func setKeyboardVisible(_ visible: Bool) {
        isKeyboardVisible = visible
        if !visible {
            isComposerFocused = false
        }
    }

    public func setComposerFocused(_ focused: Bool) {
        isComposerFocused = focused
    }
}
