import SwiftUI

public struct FiveProductItem: Identifiable, Equatable {
    public var id: String
    public var name: String
    public var shortDescription: String
    public var tint: Color
    public var isVisible: Bool
    public var isEnabled: Bool
    public var isLocked: Bool
    public var symbolName: String?

    public init(
        id: String,
        name: String,
        shortDescription: String,
        tint: Color,
        isVisible: Bool,
        isEnabled: Bool,
        isLocked: Bool,
        symbolName: String? = nil
    ) {
        self.id = id
        self.name = name
        self.shortDescription = shortDescription
        self.tint = tint
        self.isVisible = isVisible
        self.isEnabled = isEnabled
        self.isLocked = isLocked
        self.symbolName = symbolName
    }

    /// Unreleased or disabled products stay hidden. Locked products remain visible.
    public var isListed: Bool {
        isVisible && (isEnabled || isLocked)
    }

    public var isSelectable: Bool {
        isVisible && isEnabled && !isLocked
    }

    public var showsLockIcon: Bool {
        isListed && isLocked
    }

    /// Switcher rows never carry a placeholder status label.
    public var statusLabel: String? {
        nil
    }
}

public enum FiveProductHeaderMode: Equatable, Sendable {
    case standalone
    case linked
}

public struct FiveProductSwitcherModel: Equatable {
    public var products: [FiveProductItem]
    public var currentProductID: String?

    public init(products: [FiveProductItem], currentProductID: String?) {
        self.products = products
        self.currentProductID = currentProductID
    }

    public var visibleProducts: [FiveProductItem] {
        products.filter(\.isListed)
    }

    public var selectableProducts: [FiveProductItem] {
        products.filter(\.isSelectable)
    }

    public var showsSwitcher: Bool {
        currentProduct != nil && visibleProducts.count >= 2
    }

    public var headerMode: FiveProductHeaderMode {
        showsSwitcher ? .linked : .standalone
    }

    public var currentProduct: FiveProductItem? {
        selectableProducts.first { $0.id == currentProductID } ?? selectableProducts.first
    }
}

public struct ProductSwitcher: View {
    private let model: FiveProductSwitcherModel
    private let brandTitle: String
    private let standaloneTitle: String
    private let switchTitle: String
    private let lockedHint: String
    private let onSelect: ((FiveProductItem) -> Void)?
    private let onLocked: ((FiveProductItem) -> Void)?
    private let customHeader: ((FiveProductItem) -> AnyView)?

    public init(
        model: FiveProductSwitcherModel,
        brandTitle: String = "The Five",
        standaloneTitle: String = "The Five",
        switchTitle: String = "Switch product",
        lockedHint: String = "Locked",
        onSelect: ((FiveProductItem) -> Void)? = nil,
        onLocked: ((FiveProductItem) -> Void)? = nil,
        customHeader: ((FiveProductItem) -> AnyView)? = nil
    ) {
        self.model = model
        self.brandTitle = brandTitle
        self.standaloneTitle = standaloneTitle
        self.switchTitle = switchTitle
        self.lockedHint = lockedHint
        self.onSelect = onSelect
        self.onLocked = onLocked
        self.customHeader = customHeader
    }

    public var body: some View {
        if let current = model.currentProduct {
            if model.showsSwitcher, let onSelect {
                menu(current: current, onSelect: onSelect)
            } else {
                productHeader(current, interactive: false)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(brandTitle), \(current.name)")
            }
        } else {
            HStack(spacing: CGFloat.five.space8) {
                Circle()
                    .fill(Color.five.brandMark)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(standaloneTitle)
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .accessibilityElement(children: .combine)
        }
    }

    private func menu(current: FiveProductItem, onSelect: @escaping (FiveProductItem) -> Void) -> some View {
        Menu {
            Picker(switchTitle, selection: Binding(
                get: { current.id },
                set: { nextID in
                    guard nextID != current.id,
                          let next = model.selectableProducts.first(where: { $0.id == nextID })
                    else {
                        return
                    }
                    onSelect(next)
                }
            )) {
                ForEach(model.selectableProducts) { product in
                    if let symbolName = product.symbolName {
                        Label(product.name, systemImage: symbolName)
                            .tag(product.id)
                    } else {
                        Text(product.name)
                            .tag(product.id)
                    }
                }
            }
            .pickerStyle(.inline)

            // Only genuinely listed, locked products can expose an explanation, never a route.
            ForEach(model.visibleProducts.filter(\.showsLockIcon)) { product in
                Button {
                    onLocked?(product)
                } label: {
                    Label("\(product.name), \(lockedHint)", systemImage: "lock")
                }
                .disabled(onLocked == nil)
                .accessibilityLabel("\(product.name), \(lockedHint)")
                .accessibilityAddTraits(.isButton)
            }
        } label: {
            productHeader(current, interactive: true)
                .fiveGlass(in: FiveRadius.continuous(FiveRadius.menu), interactive: true)
        }
        .accessibilityLabel("\(brandTitle), \(current.name)")
        .accessibilityIdentifier("five-product-switcher")
    }

    private func productHeader(_ product: FiveProductItem, interactive: Bool) -> some View {
        HStack(spacing: CGFloat.five.space12) {
            if let customHeader {
                customHeader(product)
                    .accessibilityHidden(true)
            } else {
                productIcon(product)
                VStack(alignment: .leading, spacing: 2) {
                    Text(brandTitle)
                        .font(Font.five.caption)
                        .foregroundStyle(Color.five.inkSecondary)
                    Text(product.name)
                        .font(Font.five.rowTitle)
                        .foregroundStyle(Color.five.ink)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if interactive {
                Image(systemName: "chevron.down")
                    .font(Font.five.caption.weight(.semibold))
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, interactive ? CGFloat.five.space12 : 0)
        .padding(.vertical, CGFloat.five.space8)
        .frame(minHeight: CGFloat.five.minTapTarget)
        .contentShape(Rectangle())
    }

    private func productIcon(_ product: FiveProductItem) -> some View {
        Group {
            if let symbolName = product.symbolName {
                Image(systemName: symbolName)
                    .font(Font.five.headline)
                    .foregroundStyle(product.tint)
                    .accessibilityHidden(true)
            } else {
                Circle()
                    .fill(product.tint)
                    .frame(width: 10, height: 10)
            }
        }
        .frame(width: 36, height: 36)
        .background(product.tint.opacity(0.14), in: FiveRadius.continuous(36 * 0.28))
        .accessibilityHidden(true)
    }
}
