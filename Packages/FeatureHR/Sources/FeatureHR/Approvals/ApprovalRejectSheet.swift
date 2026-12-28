import CoreNetwork
import DesignSystem
import SwiftUI

/// Collects the reason the server requires for a rejection, within its length limit.
struct ApprovalRejectSheet: View {
    enum Preset: String, CaseIterable {
        case evidence
        case mismatch
        case outside
        case duplicate
        case notRequested
        case other
    }

    let kind: ApprovalItem.Kind
    let language: FiveAppLanguage
    let confirm: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var preset: Preset?
    @State private var text = ""

    private var copy: ApprovalsCopy {
        ApprovalsCopy(language: language)
    }

    private var writesOwnReason: Bool {
        kind != .attendance || preset == .other
    }

    private var reason: String {
        if writesOwnReason {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return preset.map { copy("preset.\($0.rawValue)") } ?? ""
    }

    private var limit: Int {
        ApprovalsModel.noteLimit(kind)
    }

    private var isReady: Bool {
        !reason.isEmpty && reason.utf16.count <= limit
    }

    var body: some View {
        NavigationStack {
            Form {
                if kind == .attendance {
                    presets
                }
                if writesOwnReason {
                    field
                }
                Section {
                    Text(copy("reject.required.\(kind.rawValue)"))
                    if kind == .attendance, reason.isEmpty {
                        Text(copy("reject.choose"))
                    }
                }
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.canvas)
            .navigationTitle(copy("reject.title"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("action.cancel")) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(copy("confirm.reject")) {
                        confirm(reason)
                        dismiss()
                    }
                    .disabled(!isReady)
                    .accessibilityIdentifier("approval-reject-confirm")
                }
            }
        }
        .environment(\.layoutDirection, language.layoutDirection)
    }

    private var presets: some View {
        Section {
            ForEach(Preset.allCases, id: \.self) { option in
                Button {
                    preset = option
                } label: {
                    HStack {
                        Text(copy("preset.\(option.rawValue)"))
                            .foregroundStyle(Color.five.ink)
                        Spacer(minLength: CGFloat.five.space8)
                        if preset == option {
                            Image(systemName: "checkmark")
                                .accessibilityHidden(true)
                        }
                    }
                    .frame(minHeight: CGFloat.five.minTapTarget)
                }
                .accessibilityAddTraits(preset == option ? .isSelected : [])
                .accessibilityIdentifier("approval-preset-\(option.rawValue.lowercased())")
            }
        }
    }

    private var field: some View {
        Section {
            TextField(copy("reject.placeholder"), text: $text, axis: .vertical)
                .lineLimit(3 ... 8)
                .accessibilityLabel(copy("reject.title"))
                .accessibilityIdentifier("approval-reject-reason")
        } footer: {
            VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                Text(copy.format("reject.count", copy.number(reason.utf16.count), copy.number(limit)))
                if reason.utf16.count > limit {
                    Text(copy("reject.tooLong"))
                        .foregroundStyle(Color.five.destructive)
                }
            }
        }
    }
}
