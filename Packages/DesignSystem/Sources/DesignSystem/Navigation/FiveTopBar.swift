import SwiftUI

public enum FiveTopBarStyle {
    case root
    case dinaRoot
    case detail
    case modal
}

public struct FiveTopBar: View {
    private let style: FiveTopBarStyle
    private let title: String
    private let switcher: FiveProductSwitcherModel?
    private let trailingActionTitle: String?
    private let cancelTitle: String
    private let confirmLabel: String
    private let notificationsLabel: String
    private let settingsLabel: String
    private let lockedHint: String
    private let switchProductTitle: String
    private let menuLabel: String
    private let waveformLabel: String
    private let backLabel: String
    private let onBack: () -> Void
    private let onCancel: () -> Void
    private let onConfirm: () -> Void
    private let onNotifications: () -> Void
    private let onSettings: () -> Void
    private let onMenu: () -> Void
    private let onWaveform: () -> Void
    private let onTrailing: () -> Void
    private let onSelectProduct: ((FiveProductItem) -> Void)?
    private let onLockedProduct: ((FiveProductItem) -> Void)?

    public init(
        style: FiveTopBarStyle,
        title: String,
        switcher: FiveProductSwitcherModel? = nil,
        trailingActionTitle: String? = nil,
        cancelTitle: String = "Cancel",
        confirmLabel: String = "Confirm",
        notificationsLabel: String = "Notifications",
        settingsLabel: String = "Settings",
        menuLabel: String = "Menu",
        lockedHint: String = "Locked",
        switchProductTitle: String = "Switch product",
        waveformLabel: String = "Voice",
        backLabel: String = "Back",
        onBack: @escaping () -> Void = {},
        onCancel: @escaping () -> Void = {},
        onConfirm: @escaping () -> Void = {},
        onNotifications: @escaping () -> Void = {},
        onSettings: @escaping () -> Void = {},
        onMenu: @escaping () -> Void = {},
        onWaveform: @escaping () -> Void = {},
        onTrailing: @escaping () -> Void = {},
        onSelectProduct: ((FiveProductItem) -> Void)? = nil,
        onLockedProduct: ((FiveProductItem) -> Void)? = nil
    ) {
        self.style = style
        self.title = title
        self.switcher = switcher
        self.trailingActionTitle = trailingActionTitle
        self.cancelTitle = cancelTitle
        self.confirmLabel = confirmLabel
        self.notificationsLabel = notificationsLabel
        self.settingsLabel = settingsLabel
        self.menuLabel = menuLabel
        self.lockedHint = lockedHint
        self.switchProductTitle = switchProductTitle
        self.waveformLabel = waveformLabel
        self.backLabel = backLabel
        self.onBack = onBack
        self.onCancel = onCancel
        self.onConfirm = onConfirm
        self.onNotifications = onNotifications
        self.onSettings = onSettings
        self.onMenu = onMenu
        self.onWaveform = onWaveform
        self.onTrailing = onTrailing
        self.onSelectProduct = onSelectProduct
        self.onLockedProduct = onLockedProduct
    }

    public var body: some View {
        Group {
            switch style {
            case .root:
                rootBar
            case .dinaRoot:
                dinaBar
            case .detail:
                detailBar
            case .modal:
                modalBar
            }
        }
        .padding(.horizontal, CGFloat.five.screenMargin)
        .frame(minHeight: 44)
    }

    private var rootBar: some View {
        HStack(spacing: CGFloat.five.space8) {
            if let switcher {
                ProductSwitcher(
                    model: switcher,
                    switchTitle: switchProductTitle,
                    lockedHint: lockedHint,
                    onSelect: onSelectProduct,
                    onLocked: onLockedProduct
                )
            } else {
                Text(title)
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
            }
            Spacer(minLength: CGFloat.five.space8)
            FiveGlassIconButton(systemName: "bell", accessibilityLabel: notificationsLabel, action: onNotifications)
            FiveGlassIconButton(systemName: "gearshape", accessibilityLabel: settingsLabel, action: onSettings)
        }
    }

    private var dinaBar: some View {
        HStack(spacing: CGFloat.five.space8) {
            FiveGlassIconButton(systemName: "line.3.horizontal", accessibilityLabel: menuLabel, action: onMenu)
            Spacer(minLength: CGFloat.five.space8)
            HStack(spacing: CGFloat.five.space8) {
                DinaOrb(size: .tab)
                Text(title)
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
            }
            .padding(.horizontal, CGFloat.five.space12)
            .frame(minHeight: 44)
            .fiveGlass(in: Capsule(), interactive: false)
            .accessibilityElement(children: .combine)
            .accessibilityLabel(title)
            Spacer(minLength: CGFloat.five.space8)
            FiveGlassIconButton(systemName: "waveform", accessibilityLabel: waveformLabel, action: onWaveform)
        }
    }

    private var detailBar: some View {
        HStack(spacing: CGFloat.five.space8) {
            FiveGlassIconButton(systemName: "chevron.backward", accessibilityLabel: backLabel, action: onBack)
            Text(title)
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .lineLimit(1)
            Spacer(minLength: CGFloat.five.space8)
            if let trailingActionTitle {
                Button(trailingActionTitle, action: onTrailing)
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                    .frame(minHeight: CGFloat.five.minTapTarget)
            }
        }
    }

    private var modalBar: some View {
        HStack(spacing: CGFloat.five.space8) {
            Button(cancelTitle, action: onCancel)
                .font(Font.five.headline)
                .foregroundStyle(Color.five.ink)
                .padding(.horizontal, CGFloat.five.space12)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .fiveGlass(in: Capsule(), interactive: true)
            Spacer(minLength: CGFloat.five.space8)
            Text(title)
                .font(Font.five.headline.weight(.bold))
                .foregroundStyle(Color.five.ink)
            Spacer(minLength: CGFloat.five.space8)
            FiveConfirmButton(accessibilityLabel: confirmLabel, action: onConfirm)
        }
    }
}
