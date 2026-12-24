import SwiftUI

public struct FiveOfflineBanner: View {
    private let title: String
    private let note: String

    public init(title: String, note: String) {
        self.title = title
        self.note = note
    }

    public var body: some View {
        HStack(spacing: CGFloat.five.space12) {
            Image(systemName: "wifi.slash")
                .foregroundStyle(Color.five.onPrimaryAction)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(Font.five.headline)
                    .foregroundStyle(Color.five.onPrimaryAction)
                Text(note)
                    .font(Font.five.caption)
                    .foregroundStyle(Color.five.onPrimaryAction.opacity(0.8))
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, CGFloat.five.space16)
        .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
        .background(Color.five.primaryAction, in: FiveRadius.continuous(FiveRadius.row))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(title). \(note)")
    }
}
