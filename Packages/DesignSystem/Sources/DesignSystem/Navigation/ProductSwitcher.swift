import SwiftUI

public struct FiveProductItem: Identifiable, Equatable {
    public var id: String
    public var name: String
    public var shortDescription: String
    public var tint: Color
    public var isVisible: Bool
    public var isEnabled: Bool
    public var isLocked: Bool

    public init(
        id: String,
        name: String,
        shortDescription: String,
        tint: Color,
        isVisible: Bool,
        isEnabled: Bool,
        isLocked: Bool
    ) {
        self.id = id
        self.name = name
        self.shortDescription = shortDescription
        self.tint = tint
        self.isVisible = isVisible
        self.isEnabled = isEnabled
        self.isLocked = isLocked
    }

    /// Unreleased or disabled products stay hidden. Locked products remain visible.
    public var isListed: Bool {
        isVisible && (isEnabled || isLocked)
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

    public var showsSwitcher: Bool {
        visibleProducts.count >= 2
    }

    public var headerMode: FiveProductHeaderMode {
        showsSwitcher ? .linked : .standalone
    }

    public var currentProduct: FiveProductItem? {
        visibleProducts.first { $0.id == currentProductID } ?? visibleProducts.first
    }
}

public struct ProductSwitcher: View {
    private let model: FiveProductSwitcherModel
    private let brandTitle: String
    private let standaloneTitle: String
    private let lockedHint: String
    private let onSelect: (FiveProductItem) -> Void
    private let onLocked: (FiveProductItem) -> Void
    private let presentsSheetOnAppear: Bool
    @State private var isPresented = false

    public init(
        model: FiveProductSwitcherModel,
        brandTitle: String = "The Five",
        standaloneTitle: String = "The Five",
        lockedHint: String = "Locked",
        presentsSheetOnAppear: Bool = false,
        onSelect: @escaping (FiveProductItem) -> Void = { _ in },
        onLocked: @escaping (FiveProductItem) -> Void = { _ in }
    ) {
        self.model = model
        self.brandTitle = brandTitle
        self.standaloneTitle = standaloneTitle
        self.lockedHint = lockedHint
        self.presentsSheetOnAppear = presentsSheetOnAppear
        self.onSelect = onSelect
        self.onLocked = onLocked
    }

    public var body: some View {
        Group {
            if model.headerMode == .standalone {
                standaloneHeader
            } else {
                switcherPill
            }
        }
        .sheet(isPresented: $isPresented) {
            switcherSheet
        }
        .onAppear {
            if presentsSheetOnAppear, model.showsSwitcher {
                isPresented = true
            }
        }
    }

    private var standaloneHeader: some View {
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
        .accessibilityLabel(standaloneTitle)
    }

    private var switcherPill: some View {
        Button {
            isPresented = true
        } label: {
            HStack(spacing: CGFloat.five.space8) {
                Circle()
                    .fill(Color.five.brandMark)
                    .frame(width: 8, height: 8)
                    .accessibilityHidden(true)
                Text(pillTitle)
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.ink)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(Font.five.caption.weight(.semibold))
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, CGFloat.five.space12)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .fiveGlass(in: Capsule(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(pillTitle)
        .accessibilityAddTraits(.isButton)
    }

    private var pillTitle: String {
        if let current = model.currentProduct {
            return "\(brandTitle) · \(current.name)"
        }
        return brandTitle
    }

    private var switcherSheet: some View {
        FiveSheet(isPresented: $isPresented, grabber: true) {
            VStack(alignment: .leading, spacing: CGFloat.five.space8) {
                Text(brandTitle)
                    .font(Font.five.sheetTitle)
                    .foregroundStyle(Color.five.ink)
                    .accessibilityAddTraits(.isHeader)
                ForEach(model.visibleProducts) { product in
                    productRow(product)
                }
            }
            .padding(CGFloat.five.screenMargin)
        }
    }

    private func productRow(_ product: FiveProductItem) -> some View {
        Button {
            if product.isLocked {
                onLocked(product)
            } else {
                onSelect(product)
                isPresented = false
            }
        } label: {
            HStack(spacing: CGFloat.five.space12) {
                Circle()
                    .fill(product.tint)
                    .frame(width: 10, height: 10)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(product.name)
                        .font(Font.five.rowTitle)
                        .foregroundStyle(Color.five.ink)
                    Text(product.shortDescription)
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                }
                Spacer(minLength: CGFloat.five.space8)
                if product.showsLockIcon {
                    Image(systemName: "lock.fill")
                        .foregroundStyle(Color.five.inkSecondary)
                        .accessibilityHidden(true)
                } else if product.id == model.currentProductID {
                    Image(systemName: "checkmark")
                        .foregroundStyle(Color.five.ink)
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, CGFloat.five.space12)
            .frame(maxWidth: .infinity, minHeight: CGFloat.five.rowMinHeight, alignment: .leading)
            .background(Color.five.surface, in: FiveRadius.continuous(FiveRadius.row))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(product.showsLockIcon ? "\(product.name), \(lockedHint)" : product.name)
        .accessibilityAddTraits(.isButton)
    }
}
