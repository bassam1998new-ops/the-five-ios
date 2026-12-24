#if DEBUG
import SwiftUI

struct TakeoverFormsHeader: View {
    let title: String
    let step: String
    let symbol: String

    var body: some View {
        HStack(alignment: .center, spacing: CGFloat.five.space12) {
            FiveSymbolImage(name: symbol)
                .font(Font.five.title2)
                .foregroundStyle(Color.five.moduleAccentLeave)
                .frame(width: 48, height: 48)
                .background(Color.five.grouped, in: FiveRadius.continuous(FiveRadius.row))
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(step)
                    .font(Font.five.hint)
                    .foregroundStyle(Color.five.inkSecondary)
                Text(title)
                    .font(Font.five.sectionTitle)
                    .foregroundStyle(Color.five.ink)
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .contain)
    }
}

struct TakeoverFormsNotice: View {
    let text: String

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: CGFloat.five.space8) {
            FiveSymbolImage(name: "info.circle")
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
        }
        .font(Font.five.hint)
        .foregroundStyle(Color.five.inkSecondary)
        .accessibilityElement(children: .combine)
    }
}

struct TakeoverFormsCTA: View {
    let title: String
    let isDisabled: Bool
    let identifier: String
    let hint: String?
    let embedded: Bool
    let action: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if !embedded {
                Divider().overlay(Color.five.hairline)
            }
            if let hint {
                Text(hint)
                    .font(Font.five.hint)
                    .foregroundStyle(Color.five.inkSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, embedded ? 0 : CGFloat.five.screenMargin)
                    .padding(.top, CGFloat.five.space8)
            }
            FiveButton(title, isDisabled: isDisabled, action: action)
                .accessibilityIdentifier(identifier)
                .frame(maxWidth: CGFloat.five.iPadContentMaxWidth)
                .padding(.horizontal, embedded ? 0 : CGFloat.five.screenMargin)
                .padding(.vertical, CGFloat.five.space8)
                .frame(maxWidth: .infinity)
        }
        .background(Color.five.canvas)
    }
}
#endif
