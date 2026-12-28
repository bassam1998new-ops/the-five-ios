import CoreNetwork
import DesignSystem
import SwiftUI

struct AddPlaceSheet: View {
    @Bindable var model: PlacesModel
    let copy: AttendanceCopy
    let close: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                if model.write.isSaved {
                    receipt
                } else {
                    fields
                    actions
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.canvas)
            .navigationTitle(copy("places.add"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("request.close"), action: close)
                        .accessibilityIdentifier("places-form-close")
                }
            }
        }
    }

    private var receipt: some View {
        Section {
            Label(copy("places.saved"), systemImage: "checkmark.circle")
                .font(Font.five.headline)
                .accessibilityIdentifier("places-saved")
            Button(copy("request.done"), action: close)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("places-done")
        }
    }

    private var fields: some View {
        Section {
            field("places.name", $model.draft.name, .name, keyboard: .text)
            field("places.latitude", $model.draft.latitude, .latitude, keyboard: .signed)
            field("places.longitude", $model.draft.longitude, .longitude, keyboard: .signed)
            field("places.radius", $model.draft.radius, .radius, keyboard: .decimal)
            Toggle(isOn: $model.draft.active) {
                Text(copy("places.active"))
            }
            .accessibilityIdentifier("places-form-active")
        }
        .disabled(model.write.isSending || model.write.unconfirmedDraft != nil)
    }

    private func field(
        _ label: String, _ text: Binding<String>, _ field: PlaceDraft.Field, keyboard: PlaceKeyboard
    ) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(copy(label))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityHidden(true)
            TextField(copy(label), text: text)
                .placeKeyboard(keyboard)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityLabel(copy(label))
                .accessibilityIdentifier("places-form-\(field.rawValue)")
            if model.showsInvalid, model.draft.invalidFields.contains(field) {
                Text(copy("places.error.\(field.rawValue)"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.destructive)
            }
            if let message = model.write.problem?.fields[wireName(field)] {
                Text(message)
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.destructive)
            }
        }
    }

    private func wireName(_ field: PlaceDraft.Field) -> String {
        switch field {
        case .name: "name"
        case .latitude: "lat"
        case .longitude: "lng"
        case .radius: "radiusMeters"
        }
    }

    private var actions: some View {
        Section {
            LiveWriteNotice(model.write, language: copy.language) { _ in
                Task { await model.load() }
            }
            if model.write.unconfirmedDraft == nil {
                Button(model.write.isSending ? copy("request.sending") : copy("places.save")) {
                    Task { await model.save() }
                }
                .font(Font.five.button)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .disabled(model.write.isSending)
                .accessibilityIdentifier("places-form-save")
            }
        }
    }
}

private enum PlaceKeyboard {
    case text, signed, decimal
}

private extension View {
    func placeKeyboard(_ kind: PlaceKeyboard) -> some View {
        #if os(iOS)
        keyboardType(kind == .text ? .default : kind == .signed ? .numbersAndPunctuation : .decimalPad)
        #else
        self
        #endif
    }
}
