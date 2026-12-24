@testable import DesignSystem
import Testing

@MainActor
struct TabBarStateTests {
    @Test func tabSwitchingUpdatesSelection() {
        let model = FiveTabBarModel()
        #expect(model.selectedTab == .home)
        model.select(.dina)
        #expect(model.selectedTab == .dina)
        model.select(.more)
        #expect(model.selectedTab == .more)
        model.select(.home)
        #expect(model.selectedTab == .home)
    }

    @Test func compactToggleHidesLabelsAndShrinksBar() {
        let model = FiveTabBarModel()
        #expect(model.isCompact == false)
        #expect(model.barHeight == 68)
        #expect(model.showsTabLabels)
        model.setCompact(true)
        #expect(model.isCompact)
        #expect(model.barHeight == 56)
        #expect(model.showsTabLabels == false)
        model.setCompact(false)
        #expect(model.barHeight == 68)
        #expect(model.showsTabLabels)
    }

    @Test func composerSwapReplacesTabBarOnDinaWhenFocused() {
        let model = FiveTabBarModel()
        model.select(.dina)
        #expect(model.showsComposer == false)
        model.setComposerFocused(true)
        #expect(model.showsComposer)
        model.setComposerFocused(false)
        #expect(model.showsComposer == false)
        model.select(.home)
        model.setComposerFocused(true)
        #expect(model.selectedTab == .home)
        #expect(model.showsComposer == false)
    }

    @Test func sendEnabledOnlyWhenComposerHasText() {
        let model = FiveTabBarModel()
        #expect(model.canSend == false)
        model.composerText = "   "
        #expect(model.canSend == false)
        model.composerText = "Ask about leave"
        #expect(model.canSend)
        model.composerText = ""
        #expect(model.canSend == false)
    }

    @Test func sendOnlyClearsAnAcceptedUnchangedDraft() {
        let model = FiveTabBarModel(selectedTab: .dina, isComposerFocused: true, composerText: "Hello")
        var attempts: [String] = []
        model.submitComposer { message in
            attempts.append(message)
            return false
        }
        #expect(model.composerText == "Hello")
        #expect(model.isComposerFocused)
        model.submitComposer { message in
            attempts.append(message)
            model.composerText = "Next draft"
            return true
        }
        #expect(model.composerText == "Next draft")
        #expect(model.isComposerFocused)
        model.submitComposer { message in
            attempts.append(message)
            return true
        }
        #expect(attempts == ["Hello", "Hello", "Next draft"])
        #expect(model.composerText.isEmpty)
        #expect(!model.isComposerFocused)
    }

    @Test func notificationBadgeFollowsFlag() {
        let model = FiveTabBarModel()
        #expect(model.showsNotificationDot == false)
        model.showsNotificationDot = true
        #expect(model.showsNotificationDot)
        model.showsNotificationDot = false
        #expect(model.showsNotificationDot == false)
    }

    @Test func keyboardHidesBarUnlessComposerSwapIsActive() {
        let model = FiveTabBarModel()
        model.setKeyboardVisible(true)
        #expect(model.isBarHidden)
        model.select(.dina)
        model.setComposerFocused(true)
        #expect(model.isBarHidden == false)
        #expect(model.showsComposer)
    }

    @Test func tabAnnouncementsIncludeIndexAndCount() {
        #expect(FiveTab.home.announcement(index: 1, count: 3, arabic: false) == "Home, tab 1 of 3")
        #expect(FiveTab.dina.announcement(index: 2, count: 3, arabic: false) == "Dina, tab 2 of 3")
        #expect(FiveTab.more.announcement(index: 3, count: 3, arabic: true) == "المزيد، علامة تبويب 3 من 3")
    }
}
