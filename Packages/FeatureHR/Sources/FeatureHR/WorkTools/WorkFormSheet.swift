import CoreNetwork
import DesignSystem
import SwiftUI

/// The frame of every add and edit sheet: cancel, one save button and the result under the fields.
struct WorkFormSheet<Fields: View>: View {
    let title: String
    let identifier: String
    let write: OnceWrite
    let copy: WorkCopy
    let save: () async -> Bool
    let close: () -> Void
    var isAdmitted = true
    @ViewBuilder let fields: () -> Fields

    var body: some View {
        NavigationStack {
            Form {
                if isAdmitted {
                    fields()
                        .disabled(write.isLocked || write.savedEarlier)
                    Section {
                        OnceWriteNotice(write: write, language: copy.language)
                        if write.phase != .unconfirmed, !write.savedEarlier {
                            Button(copy.shared(write.isSending ? "saving" : "save")) {
                                Task {
                                    if await save() {
                                        close()
                                    }
                                }
                            }
                            .font(Font.five.button)
                            .frame(minHeight: CGFloat.five.minTapTarget)
                            .disabled(write.isSending)
                            .accessibilityIdentifier("\(identifier)-save")
                        }
                    }
                } else {
                    Text(LiveCopy.title(APIProblem(.denied), language: copy.language))
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy.shared("cancel"), action: close)
                        .accessibilityIdentifier("\(identifier)-cancel")
                }
            }
        }
        .environment(\.layoutDirection, copy.language.layoutDirection)
        .interactiveDismissDisabled(write.isSending)
    }
}

/// One labelled text field with its own error line.
struct WorkTextField: View {
    let label: String
    @Binding var text: String
    let identifier: String
    var error: String?
    var lines: ClosedRange<Int> = 1 ... 1

    var body: some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(label)
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityHidden(true)
            TextField(label, text: $text, axis: lines.upperBound > 1 ? .vertical : .horizontal)
                .lineLimit(lines)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityLabel(label)
                .accessibilityIdentifier(identifier)
            if let error {
                Text(error)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.destructive)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A date chosen and shown in one time zone, the workplace's unless the record has its own.
struct WorkDatePicker: View {
    let label: String
    @Binding var date: Date
    var components: DatePickerComponents = .date
    let language: FiveAppLanguage
    let identifier: String
    var zone = WorkplaceTime.zone

    var body: some View {
        DatePicker(label, selection: $date, displayedComponents: components)
            .environment(\.timeZone, zone)
            .environment(\.calendar, WorkplaceTime.calendar(in: zone))
            .environment(\.locale, FiveLocale.westernDigits(for: language.locale))
            .accessibilityIdentifier(identifier)
    }
}
