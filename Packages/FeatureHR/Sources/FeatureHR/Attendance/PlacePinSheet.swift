import CoreNetwork
import DesignSystem
import SwiftUI
#if canImport(MapKit)
import MapKit
#endif

/// Choose a pin on the system map, or type it.
struct PlacePinSheet: View {
    @Bindable var model: PlaceChangeModel
    let copy: AttendanceCopy
    let close: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                #if canImport(MapKit)
                Section {
                    PinMap(draft: $model.pin, label: copy("places.location"))
                    Text(copy("places.mapHint"))
                        .font(Font.five.secondary)
                        .foregroundStyle(Color.five.inkSecondary)
                }
                #endif
                Section {
                    field("places.latitude", $model.pin.latitude, .latitude)
                    field("places.longitude", $model.pin.longitude, .longitude)
                    field("places.radius", $model.pin.radius, .radius)
                    field("places.accuracy", $model.pin.accuracy, .accuracy)
                }
                Section {
                    Button(copy("places.savePin")) {
                        Task {
                            await model.savePin()
                            // The answer, whatever it is, is shown on the place.
                            if !model.showsInvalid {
                                close()
                            }
                        }
                    }
                    .font(Font.five.button)
                    .frame(minHeight: CGFloat.five.minTapTarget)
                    .disabled(!model.canSend)
                    .accessibilityIdentifier("place-pin-save")
                }
            }
            .scrollContentBackground(.hidden)
            .background(Color.five.canvas)
            .navigationTitle(model.place?.name ?? "")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(copy("request.close"), action: close)
                        .accessibilityIdentifier("place-pin-close")
                }
            }
        }
    }

    private func field(_ label: String, _ text: Binding<String>, _ field: PinDraft.Field) -> some View {
        VStack(alignment: .leading, spacing: CGFloat.five.space4) {
            Text(copy(label))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
                .accessibilityHidden(true)
            TextField(copy(label), text: text)
                #if os(iOS)
                .keyboardType(.numbersAndPunctuation)
                #endif
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityLabel(copy(label))
                .accessibilityIdentifier("place-pin-\(field.rawValue)")
            if model.showsInvalid, model.pin.invalidFields.contains(field) {
                Text(copy("places.error.pin.\(field.rawValue)"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.destructive)
            }
        }
    }
}

#if canImport(MapKit)
/// A tap moves the pin. The camera starts at the pin, or over Cairo when there is none.
private struct PinMap: View {
    @Binding var draft: PinDraft
    let label: String

    var body: some View {
        MapReader { proxy in
            Map(initialPosition: .region(start)) {
                if let point = draft.coordinate {
                    Marker(label, coordinate: .init(latitude: point.latitude, longitude: point.longitude))
                }
            }
            .onTapGesture { location in
                if let point = proxy.convert(location, from: .local) {
                    draft.set(latitude: point.latitude, longitude: point.longitude)
                }
            }
        }
        .frame(minHeight: 280)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("place-pin-map")
    }

    private var start: MKCoordinateRegion {
        let point = draft.coordinate
        return MKCoordinateRegion(
            center: .init(latitude: point?.latitude ?? 30.0444, longitude: point?.longitude ?? 31.2357),
            latitudinalMeters: point == nil ? 20000 : 600, longitudinalMeters: point == nil ? 20000 : 600
        )
    }
}
#endif
