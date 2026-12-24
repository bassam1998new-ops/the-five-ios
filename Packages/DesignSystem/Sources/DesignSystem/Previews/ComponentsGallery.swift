#if DEBUG
import SwiftUI

public struct ComponentsGallery: View {
    @State private var appearance: ColorScheme
    @State private var arabic: Bool
    @State private var tabModel = FiveTabBarModel(showsNotificationDot: true)
    @State private var fieldText = ""
    @State private var notesText = ""
    @State private var searchText = ""
    @State private var stepperValue = 2
    @State private var menuValue = "Annual"
    @State private var toggleOn = true
    @State private var segment = "Week"
    @State private var filterActive = true
    @State private var checkSelected = true
    @State private var iconSelection = "calendar"
    @State private var swatchSelection = 0
    @State private var toastPresented = true
    @State private var selectedProductID = "hr"
    @State private var composerText: String
    @FocusState private var composerFocused: Bool
    private let section: ComponentsGallerySection

    public init(
        appearance: ColorScheme = .light,
        arabic: Bool = false,
        section: ComponentsGallerySection = .overview,
        initialComposerDraft: String = ""
    ) {
        _appearance = State(initialValue: appearance)
        _arabic = State(initialValue: arabic)
        self.section = section
        _composerText = State(initialValue: initialComposerDraft)
    }

    public var body: some View {
        let locale = arabic ? Locale(identifier: "ar_SA") : Locale(identifier: "en_US")
        ScrollView {
            VStack(
                alignment: .leading,
                spacing: section == .cards ? CGFloat.five.space16 : CGFloat.five.space24
            ) {
                if showsTopChrome {
                    topChrome
                        .padding(.horizontal, section == .switcher ? 0 : -CGFloat.five.screenMargin)
                }
                content(locale: locale)
            }
            .padding(.horizontal, CGFloat.five.screenMargin)
            .padding(.vertical, CGFloat.five.space16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // Only the canvas extends into the system safe areas, never scrolling text.
        .clipped()
        .scrollDismissesKeyboard(.interactively)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if section == .dina {
                composerPreview
                    .padding(.horizontal, CGFloat.five.screenMargin)
                    .padding(.vertical, CGFloat.five.space8)
                    .background(Color.five.canvas)
            } else if showsTabBar {
                FiveTabBar(
                    model: tabModel,
                    arabic: arabic,
                    composerPlaceholder: copy.askDina,
                    addLabel: copy.add,
                    micLabel: copy.mic,
                    sendLabel: copy.send
                )
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            Color.five.canvas.ignoresSafeArea()
        }
        .environment(\.locale, locale)
        .environment(\.layoutDirection, arabic ? .rightToLeft : .leftToRight)
        .preferredColorScheme(appearance)
        .onAppear { menuValue = copy.annual; segment = copy.week }
    }

    private var showsTabBar: Bool {
        section == .top || section == .overview
    }

    private var showsTopChrome: Bool {
        section != .cards && section != .states && section != .dina
    }

    @ViewBuilder
    private var topChrome: some View {
        if section == .switcher {
            HStack {
                ProductSwitcher(
                    model: linkedSwitcher,
                    switchTitle: copy.switchProduct,
                    lockedHint: copy.lockedHint,
                    onSelect: { selectedProductID = $0.id }
                )
                Spacer(minLength: 0)
            }
        } else {
            FiveTopBar(
                style: .root,
                title: copy.brand,
                switcher: linkedSwitcher,
                notificationsLabel: copy.notifications,
                settingsLabel: copy.settings,
                lockedHint: copy.lockedHint,
                switchProductTitle: copy.switchProduct,
                onSelectProduct: { selectedProductID = $0.id }
            )
        }
    }

    @ViewBuilder
    private func content(locale: Locale) -> some View {
        switch section {
        case .top, .overview:
            buttonsSection
            inputsSection(locale: locale)
            selectionSection
        case .cards:
            cardsSection(locale: locale)
        case .dina:
            dinaSection
        case .states:
            statesSection
        case .switcher:
            switcherPreview
        }
    }

    private func galleryBlock(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space12) {
            Text(title)
                .font(Font.five.sectionTitle)
                .foregroundStyle(Color.five.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var copy: GalleryCopy {
        arabic ? .arabic : .english
    }

    private var sampleDate: Date {
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.year = 2026
        components.month = 3
        components.day = 9
        return components.date ?? Date(timeIntervalSince1970: 0)
    }

    private var linkedSwitcher: FiveProductSwitcherModel {
        FiveProductSwitcherModel(
            products: [
                FiveProductItem(
                    id: "hr",
                    name: copy.hr,
                    shortDescription: copy.hrHint,
                    tint: Color.five.productTintHr,
                    isVisible: true,
                    isEnabled: true,
                    isLocked: false,
                    symbolName: "person.2.fill"
                ),
                FiveProductItem(
                    id: "workplace",
                    name: copy.workplace,
                    shortDescription: copy.workplaceHint,
                    tint: Color.five.productTintWorkplace,
                    isVisible: true,
                    isEnabled: true,
                    isLocked: false,
                    symbolName: "building.2.fill"
                ),
            ],
            currentProductID: selectedProductID
        )
    }
}

extension ComponentsGallery {
    private var buttonsSection: some View {
        galleryBlock(copy.buttons) {
            FiveButton(copy.approve, role: .primary) {}
            FiveButton(copy.secondary, role: .secondary) {}
            FiveButton(copy.ghost, role: .ghost) {}
            FiveButton(copy.reject, role: .destructive) {}
            FiveButton(copy.loading, role: .primary, isLoading: true) {}
            HStack(spacing: CGFloat.five.space12) {
                FiveGlassIconButton(systemName: "bell", accessibilityLabel: copy.notifications) {}
                FiveConfirmButton(accessibilityLabel: copy.confirm) {}
                FiveConfirmButton(accessibilityLabel: copy.confirm, isDisabled: true) {}
            }
            FiveDecisionRow(
                approveTitle: copy.approve,
                rejectTitle: copy.reject,
                onApprove: {},
                onReject: {}
            )
        }
    }

    private func inputsSection(locale: Locale) -> some View {
        galleryBlock(copy.inputs) {
            FiveTextField(label: copy.name, text: $fieldText)
            FiveSearchCapsule(
                text: $searchText,
                placeholder: copy.search,
                micLabel: copy.mic,
                filterLabel: copy.filter,
                clearLabel: copy.clear
            )
            FiveAdaptiveStack {
                FiveDateChip(date: sampleDate, locale: locale)
                FiveDateChip(date: sampleDate, locale: locale, state: .selected)
                FiveStepper(
                    value: $stepperValue,
                    range: 1 ... 5,
                    locale: locale,
                    decrementLabel: copy.decrease,
                    incrementLabel: copy.increase
                )
            }
            FiveMenuPicker(title: copy.leaveType, selection: $menuValue, options: [copy.annual, copy.sick])
            FiveNotesEditor(label: copy.notes, text: $notesText)
        }
    }

    private var selectionSection: some View {
        galleryBlock(copy.selection) {
            FiveToggle(copy.reminders, isOn: $toggleOn)
            FiveSegmented(options: [copy.week, copy.month], selection: $segment)
            HStack {
                FiveFilterChip(copy.pending, isActive: filterActive) { filterActive.toggle() }
                FiveFilterChip(copy.approved, isActive: !filterActive) { filterActive.toggle() }
            }
            FiveCheckRow(title: copy.annual, isSelected: checkSelected) { checkSelected.toggle() }
            FiveIconPicker(
                symbols: ["calendar", "clock", "person", "doc", "bell", "gearshape"],
                selection: $iconSelection,
                labelForSymbol: { $0 }
            )
            FiveSwatchRow(
                colors: Color.five.pastelPicker,
                selection: $swatchSelection,
                labels: Color.five.pastelPicker.indices.map { "\(copy.swatch) \($0 + 1)" }
            )
        }
    }

    private func cardsSection(locale: Locale) -> some View {
        let amount = FiveLocale.formatDecimal(14250, locale: locale)
        let days = FiveLocale.formatInteger(3, locale: locale)
        let balance = FiveLocale.formatInteger(12, locale: locale)
        return galleryBlock(copy.cards) {
            HStack(alignment: .top, spacing: CGFloat.five.hubGutter) {
                FiveModuleCard(title: copy.leave, systemName: "calendar", accent: Color.five.moduleAccentLeave)
                FiveModuleCard(
                    title: copy.attendance,
                    systemName: "clock",
                    accent: Color.five.moduleAccentAttendance
                )
            }
            groupedPreview
            clockPreview
            approvalPreview(locale: locale, days: days, balance: balance)
            payrollPreview(amount: amount)
        }
    }

    private var groupedPreview: some View {
        FiveGroupedCard(rows: [
            FiveGroupedRow(id: "profile", title: copy.profile, subtitle: copy.profileHint),
            FiveGroupedRow(id: "docs", title: copy.documents),
        ])
    }

    private var clockPreview: some View {
        FiveClockInCard(
            moduleLabel: copy.attendance,
            status: .pending,
            statusLabel: copy.pending,
            shiftTime: "09:41",
            location: copy.hq,
            actionTitle: copy.clockIn,
            onAction: {}
        )
    }

    private func approvalPreview(locale: Locale, days: String, balance: String) -> some View {
        FiveApprovalCard(
            name: copy.employee,
            type: copy.leave,
            duration: "\(days) \(copy.days)",
            status: .pending,
            statusLabel: copy.pending,
            dateRange: FiveDateChipFormat.string(for: sampleDate, locale: locale),
            balance: "\(copy.leaveBalance): \(balance) \(copy.days)",
            approveTitle: copy.approve,
            rejectTitle: copy.reject,
            approveActionName: copy.approve,
            rejectActionName: copy.reject
        )
    }

    private func payrollPreview(amount: String) -> some View {
        let locale = arabic ? Locale(identifier: "ar_SA") : Locale(identifier: "en_US")
        return FivePayrollCard(
            period: copy.period,
            netPay: "SAR \(amount)",
            status: .approved,
            statusLabel: copy.approved,
            rows: [
                FivePayrollBreakdownRow(
                    id: "basic",
                    title: copy.basic,
                    amount: FiveLocale.formatDecimal(12000, locale: locale)
                ),
                FivePayrollBreakdownRow(
                    id: "allowance",
                    title: copy.allowance,
                    amount: FiveLocale.formatDecimal(2250, locale: locale)
                ),
            ]
        )
    }

    private var dinaSection: some View {
        galleryBlock(copy.dina) {
            DinaMessage(role: .assistant, text: copy.dinaHello)
            DinaMessage(role: .user, text: copy.dinaAsk)
            DinaPromptChips(prompts: [copy.promptLeave, copy.promptPay], onSelect: { _ in })
            DinaThinkingPill(status: copy.thinking)
        }
    }

    private var composerPreview: some View {
        DinaComposer(
            text: $composerText,
            isFocused: $composerFocused,
            placeholder: copy.askDina,
            addLabel: copy.add,
            micLabel: copy.mic,
            sendLabel: copy.send
        )
    }

    private var statesSection: some View {
        galleryBlock(copy.states) {
            FiveEmptyState(
                systemName: "tray",
                title: copy.emptyTitle,
                subtitle: copy.emptySubtitle,
                actionTitle: copy.create,
                action: {}
            )
            FiveSkeletonGroup(loadingLabel: copy.loadingContent)
            FiveErrorState(
                title: copy.errorTitle,
                explanation: copy.errorBody,
                retryTitle: copy.retry,
                onRetry: {}
            )
            FiveOfflineBanner(title: copy.offline, note: copy.savedData)
            FiveLockedState(
                title: copy.lockedTitle,
                explanation: copy.lockedBody,
                askDinaTitle: copy.askDina,
                onAskDina: {}
            )
            FiveToast(message: copy.toast, undoTitle: copy.undo, onUndo: {})
        }
    }

    private var switcherPreview: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space24) {
            Divider()
            if let current = linkedSwitcher.currentProduct {
                VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                    Text(copy.currentProduct)
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                    Text(current.name)
                        .font(Font.five.largeTitle)
                        .foregroundStyle(Color.five.ink)
                    Text(current.shortDescription)
                        .font(Font.five.body)
                        .foregroundStyle(Color.five.inkSecondary)
                }
                .accessibilityElement(children: .contain)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
