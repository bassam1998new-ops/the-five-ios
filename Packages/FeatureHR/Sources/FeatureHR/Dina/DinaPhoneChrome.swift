import DesignSystem
import SwiftUI

enum DinaSurface: String, CaseIterable, Sendable {
    case home, files, more

    var symbol: String {
        switch self {
        case .home: "house"
        case .files: "folder"
        case .more: "ellipsis"
        }
    }

    var labelKey: String { "surface.\(rawValue)" }
}

struct DinaPhoneHeader: View {
    let copy: DinaCopy
    let title: String
    let workspace: String
    let enabled: Bool
    let back: () -> Void
    let newChat: () -> Void
    let history: () -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                VStack(spacing: 8) {
                    titlePill
                    HStack {
                        backButton
                        Spacer()
                        newButton
                        historyButton
                    }
                }
            } else {
                HStack(spacing: 8) {
                    backButton
                    titlePill
                    newButton
                    historyButton
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dina-phone-header")
    }

    private var backButton: some View {
        DinaCircleButton(symbol: "chevron.backward", label: copy("chrome.back"), action: back)
            .accessibilityIdentifier("dina-back-to-hr")
    }

    private var newButton: some View {
        DinaCircleButton(symbol: "square.and.pencil", label: copy("new"), action: newChat)
            .disabled(!enabled)
            .accessibilityIdentifier("dina-new-chat")
    }

    private var historyButton: some View {
        DinaCircleButton(symbol: "line.3.horizontal", label: copy("chrome.chats"), action: history)
            .disabled(!enabled)
            .accessibilityIdentifier("dina-history")
    }

    private var titlePill: some View {
        VStack(spacing: 1) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
            Text(workspace)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(typeSize.isAccessibilitySize ? nil : 2)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity, minHeight: 44)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .fiveGlass(in: Capsule())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("dina-title")
    }
}

struct DinaCircleButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Color.primary)
                .frame(width: 44, height: 44)
                .fiveGlass(in: Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Like the web phone dock, the selected icon sits inside one sliding neutral pill. The published
/// phone contract has no Approvals reader, so it is not presented as a dead tab here.
struct DinaPhoneDock: View {
    let copy: DinaCopy
    let selected: DinaSurface
    let choose: (DinaSurface) -> Void

    @Namespace private var pill
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            ForEach(DinaSurface.allCases, id: \.self) { surface in
                Button {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.26)) {
                        choose(surface)
                    }
                } label: {
                    Image(systemName: surface.symbol)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(Color.primary)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background {
                            if selected == surface {
                                Capsule()
                                    .fill(Color.five.controlFill)
                                    .matchedGeometryEffect(id: "dina-dock", in: pill)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(copy(surface.labelKey))
                .accessibilityAddTraits(selected == surface ? .isSelected : [])
                .accessibilityIdentifier(surface == .files ? "dina-files-link" : "dina-tab-\(surface.rawValue)")
            }
        }
        .padding(5)
        .frame(minHeight: 56)
        .fiveGlass(in: Capsule(), interactive: true)
        .frame(maxWidth: 360)
        .padding(.horizontal, 24)
        .padding(.vertical, 6)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("dina-phone-dock")
    }
}

struct DinaSearchField: View {
    @Binding var text: String
    let prompt: String

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass").accessibilityHidden(true)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .accessibilityLabel(prompt)
        }
        .font(.body)
        .foregroundStyle(Color.primary)
        .padding(.horizontal, 16)
        .frame(minHeight: 44)
        .background(Color.five.controlFill, in: Capsule())
    }
}
