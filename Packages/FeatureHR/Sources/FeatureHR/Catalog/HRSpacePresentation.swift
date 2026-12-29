import CoreContracts
import DesignSystem
import SwiftUI

/// A visual directory of the exact destinations supplied by the root's current space.
/// NavigationLink retains the original typed NavigationStack route and accessibility identifier.
public struct HRSpaceDirectory: View {
    let destinations: [HRSpaceDestination]
    let language: FiveAppLanguage
    let usesTiles: Bool

    @Environment(\.dynamicTypeSize) private var typeSize

    public init(destinations: [HRSpaceDestination], language: FiveAppLanguage, usesTiles: Bool = false) {
        self.destinations = destinations
        self.language = language
        self.usesTiles = usesTiles
    }

    public var body: some View {
        if usesTiles {
            tiles
        } else {
            rows
        }
    }

    private var rows: some View {
        List(destinations, id: \.self) { destination in
            NavigationLink(value: destination) {
                FiveRecordRow(title(destination), leading: .symbol(destination.entry.symbol))
            }
            .accessibilityLabel(title(destination))
            .accessibilityIdentifier(identifier(destination))
            .listRowBackground(Color.five.surface)
        }
        .fiveBoardList()
        .fiveInsetGroupedListStyle()
    }

    private var columns: [GridItem] {
        if typeSize.isAccessibilitySize {
            return [GridItem(.flexible())]
        }
        return [GridItem(.adaptive(minimum: 144), spacing: CGFloat.five.space12, alignment: .top)]
    }

    private var tiles: some View {
        ScrollView {
            LazyVGrid(columns: columns, alignment: .leading, spacing: CGFloat.five.space12) {
                ForEach(destinations, id: \.self) { destination in
                    NavigationLink(value: destination) {
                        tile(destination)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(title(destination))
                    .accessibilityIdentifier(identifier(destination))
                }
            }
            .padding(.horizontal, CGFloat.five.screenMargin)
            .padding(.vertical, CGFloat.five.space12)
        }
        .background(Color.five.canvas)
    }

    private func tile(_ destination: HRSpaceDestination) -> some View {
        FiveSurface(padding: CGFloat.five.space12) {
            VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                Text(title(destination))
                    .font(Font.five.rowTitle)
                    .foregroundStyle(Color.five.ink)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Image(systemName: destination.entry.symbol)
                        .font(Font.five.headline)
                        .foregroundStyle(Color.five.badgeAccentFg)
                        .frame(width: 36, height: 36)
                        .background(Color.five.badgeAccentBg, in: FiveRadius.continuous(FiveRadius.chip))
                        .accessibilityHidden(true)
                    Spacer(minLength: CGFloat.five.space8)
                    Image(systemName: "chevron.forward")
                        .font(Font.five.hint.weight(.semibold))
                        .foregroundStyle(Color.five.chevron)
                        .flipsForRightToLeftLayoutDirection(true)
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 76, alignment: .leading)
        }
        .contentShape(Rectangle())
    }

    private func title(_ destination: HRSpaceDestination) -> String {
        FiveLocalization.text(destination.entry.titleKey, language: language)
    }

    private func identifier(_ destination: HRSpaceDestination) -> String {
        "hr-space-page-\(destination.entry.titleKey)"
    }
}

/// Same-workspace space picker. It shows no inferred roles and never authorizes an option.
public struct HRSpacePickerSheet: View {
    let spaces: [HRSpace]
    let selected: HRSpace
    let organizationName: String
    let title: String
    let currentLabel: String
    let cancelLabel: String
    let name: (HRSpace) -> String
    let onSelect: (HRSpace) -> Void
    let onCancel: () -> Void

    public init(
        spaces: [HRSpace], selected: HRSpace, organizationName: String,
        title: String, currentLabel: String, cancelLabel: String,
        name: @escaping (HRSpace) -> String, onSelect: @escaping (HRSpace) -> Void, onCancel: @escaping () -> Void
    ) {
        self.spaces = spaces
        self.selected = selected
        self.organizationName = organizationName
        self.title = title
        self.currentLabel = currentLabel
        self.cancelLabel = cancelLabel
        self.name = name
        self.onSelect = onSelect
        self.onCancel = onCancel
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: CGFloat.five.space12) {
                FivePageHeader(title, subtitle: organizationName)
                    .accessibilityIdentifier("hr-space-picker-title")
                ForEach(spaces, id: \.self) { option in
                    choice(option)
                }
                FiveButton(cancelLabel, role: .secondary, action: onCancel)
                    .accessibilityIdentifier("hr-space-picker-cancel")
            }
            .padding(CGFloat.five.space16)
        }
        .background(Color.five.surface)
    }

    private func choice(_ option: HRSpace) -> some View {
        Button {
            onSelect(option)
        } label: {
            FiveRecordRow(
                name(option), subtitle: option == selected ? currentLabel : nil,
                leading: .symbol(option == .management ? "person.2" : "person.crop.circle"),
                showsChevron: option != selected
            ) {
                if option == selected {
                    Image(systemName: "checkmark")
                        .font(Font.five.headline)
                        .foregroundStyle(Color.five.badgeAccentFg)
                        .accessibilityHidden(true)
                }
            }
            .padding(CGFloat.five.space12)
            .background(
                option == selected ? Color.five.badgeAccentBg : Color.five.surface,
                in: FiveRadius.continuous(FiveRadius.card)
            )
            .overlay(FiveRadius.continuous(FiveRadius.card).strokeBorder(Color.five.hairline, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name(option))
        .accessibilityValue(option == selected ? currentLabel : "")
        .accessibilityAddTraits(option == selected ? .isSelected : [])
        .accessibilityIdentifier(option == .management ? "hr-space-management" : "hr-space-employee")
    }
}
