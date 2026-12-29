import SwiftUI

/// Visual suffix only. Product availability stays in the entitlement/router layer.
public enum FiveWebsiteWordmarkProduct: Sendable {
    case hr
    case workplace

    fileprivate var assetName: String {
        switch self {
        case .hr: "fiveWebsiteHR"
        case .workplace: "fiveWebsiteWorkplace"
        }
    }

    fileprivate var spokenName: String {
        switch self {
        case .hr: "The Five HR"
        case .workplace: "The Five Workplace"
        }
    }

    fileprivate var aspectWidth: CGFloat {
        switch self {
        case .hr: 42 / 30.48
        case .workplace: 332 / 70 * 1.12
        }
    }

    fileprivate var aspectHeight: CGFloat {
        switch self {
        case .hr: 30 / 30.48
        case .workplace: 1.12
        }
    }
}

/// The publicly served, fixed Latin wordmark. It remains LTR in Arabic screens.
public struct FiveWebsiteWordmark: View {
    private let product: FiveWebsiteWordmarkProduct?
    private let height: CGFloat

    public init(product: FiveWebsiteWordmarkProduct? = nil, height: CGFloat = 28) {
        self.product = product
        self.height = height
    }

    public var body: some View {
        HStack(alignment: .top, spacing: height * 5 / 30.48) {
            Image("fiveWebsiteMaster", bundle: .module)
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(width: height * 244 / 62, height: height)
                .accessibilityHidden(true)
            if let product {
                Image(product.assetName, bundle: .module)
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: height * product.aspectWidth, height: height * product.aspectHeight)
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(Color.five.identityInk)
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: product?.spokenName ?? "The Five"))
    }
}

/// The compact, approved spelling from the master wordmark, not the old numeral mark.
public struct FiveWebsiteCompactMark: View {
    private let width: CGFloat

    public init(width: CGFloat = 44) {
        self.width = width
    }

    public var body: some View {
        Image("fiveWebsiteCompact", bundle: .module)
            .renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: width)
            .foregroundStyle(Color.five.identityInk)
            .accessibilityLabel(Text(verbatim: "The Five"))
    }
}
