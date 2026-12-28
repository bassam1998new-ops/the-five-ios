import CoreNetwork
import DesignSystem
import SwiftUI

/// Filters retain their actual model values, including nil and UUID-backed choices.
/// Localized labels are presentation only, never used to look a record up.
struct BoardMenuFilter<Value: Hashable>: View {
    let title: String
    @Binding var selection: Value
    let options: [Value]
    let name: (Value) -> String
    var showsTitle = false

    var body: some View {
        Menu {
            ForEach(options, id: \.self) { option in
                Button {
                    selection = option
                } label: {
                    if selection == option {
                        Label(name(option), systemImage: "checkmark")
                    } else {
                        Text(name(option))
                    }
                }
                .accessibilityAddTraits(selection == option ? .isSelected : [])
            }
        } label: {
            HStack(spacing: CGFloat.five.space8) {
                Text(showsTitle ? "\(title): \(name(selection))" : name(selection))
                    .font(Font.five.button)
                    .fixedSize(horizontal: false, vertical: true)
                Image(systemName: "chevron.down")
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color.five.ink)
            .padding(.horizontal, CGFloat.five.space12)
            .frame(minHeight: CGFloat.five.minTapTarget)
            .background(Color.five.surface, in: Capsule())
            .overlay { Capsule().strokeBorder(Color.five.hairline, lineWidth: 1) }
        }
        .disabled(options.isEmpty)
        .accessibilityLabel(title)
        .accessibilityValue(name(selection))
    }
}

/// A typed set of mutually exclusive page filters. The selection is the model enum,
/// not a localized string, and the controls stack at accessibility text sizes.
struct BoardSegments<Value: Hashable>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Binding var selection: Value
    let options: [Value]
    let name: (Value) -> String

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: CGFloat.five.space4))
            : AnyLayout(HStackLayout(spacing: CGFloat.five.space4))
        layout {
            ForEach(options, id: \.self) { option in
                Button {
                    selection = option
                } label: {
                    Text(name(option))
                        .font(Font.five.button)
                        .foregroundStyle(selection == option ? Color.five.onPrimaryAction : Color.five.inkSecondary)
                        .padding(.horizontal, CGFloat.five.space8)
                        .frame(maxWidth: .infinity, minHeight: CGFloat.five.minTapTarget)
                        .fixedSize(horizontal: false, vertical: true)
                        .background(selection == option ? Color.five.primaryAction : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selection == option ? [.isButton, .isSelected] : .isButton)
            }
        }
        .padding(CGFloat.five.space4)
        .background(Color.five.controlFill, in: RoundedRectangle(cornerRadius: FiveRadius.groupedCard))
        .fiveAnimation(FiveMotion.tabSwitch, value: selection)
    }
}

/// The status accent and initial letters decorate existing records only.
enum BoardRecordPresentation {
    static func initials(_ name: String) -> String {
        name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first)
            .map { String($0).uppercased() }.joined()
    }

    static func leading(_ name: String?) -> FiveRecordLeading {
        let text = name.map(initials) ?? ""
        return text.isEmpty ? .symbol("person") : .initials(text)
    }

    static func assetTone(_ status: AssetStatus) -> FiveStatusKind? {
        switch status {
        case .inStock: .approved
        case .assigned: nil
        case .maintenance: .pending
        case .retired, .other: .draft
        }
    }

    static func projectTone(_ status: ProjectStatus) -> FiveStatusKind? {
        switch status {
        case .active: nil
        case .onHold: .pending
        case .done: .approved
        case .other: .draft
        }
    }

    static func supportTone(_ status: String) -> FiveStatusKind? {
        switch status {
        case "open", "in_progress": nil
        case "waiting": .pending
        case "resolved": .approved
        default: .draft
        }
    }
}

struct BoardRecordBadge: View {
    let title: String
    let tone: FiveStatusKind?

    var body: some View {
        if let tone {
            FiveStatusBadge(kind: tone, label: title)
        } else {
            FiveStatusBadge(accent: title)
        }
    }
}
