import CoreNetwork
import DesignSystem
import SwiftUI

struct ServiceRequestSheet: View {
    @Bindable var model: ServiceRequestModel
    let copy: WorkCopy
    let sent: () async -> Void
    let close: () -> Void
    @State private var picks = false

    /// The words about a chosen file are the same as for any document.
    private var files: DocumentsCopy {
        DocumentsCopy(language: copy.language)
    }

    var body: some View {
        RequestFormSheet(
            title: copy("service.ask"), identifier: "requests-service", write: model.write,
            canSend: model.draft != nil, copy: copy, send: model.send, sent: sent, close: close
        ) {
            Picker(copy("service.kind"), selection: $model.kind) {
                ForEach(ServiceRequestModel.Kind.allCases, id: \.self) { Text(copy("kind.\($0)")).tag($0) }
            }
            .accessibilityIdentifier("requests-service-kind")
            switch model.kind {
            case .transportation: trip
            case .accommodation: stay
            }
            WorkTextField(
                label: copy("amount"), text: $model.amount, identifier: "requests-service-amount",
                error: model.isAmountInvalid ? copy("amount.invalid") : nil
            )
            .fieldKeyboard(.amount)
            WorkTextField(
                label: copy("note"), text: $model.note, identifier: "requests-service-note", lines: 1 ... 4
            )
            proof
        }
        .filePicker(isPresented: $picks, chosen: model.choose)
    }

    @ViewBuilder
    private var trip: some View {
        Picker(copy("trip"), selection: $model.trip) {
            ForEach(TripKind.allCases, id: \.self) { Text(copy("trip.\($0.rawValue)")).tag($0) }
        }
        .accessibilityIdentifier("requests-service-trip")
        date("date", $model.start, identifier: "requests-service-date")
        WorkTextField(label: copy("origin"), text: $model.origin, identifier: "requests-service-origin")
        WorkTextField(
            label: copy("destination"), text: $model.destination, identifier: "requests-service-destination"
        )
    }

    @ViewBuilder
    private var stay: some View {
        Picker(copy("stay"), selection: $model.stay) {
            ForEach(StayKind.allCases, id: \.self) { Text(copy("stay.\($0.rawValue)")).tag($0) }
        }
        .accessibilityIdentifier("requests-service-stay")
        date("checkIn", $model.start, identifier: "requests-service-check-in")
        date("checkOut", $model.end, identifier: "requests-service-check-out")
        WorkTextField(label: copy("city"), text: $model.city, identifier: "requests-service-city")
        Stepper(copy.plural("guests", model.guests), value: $model.guests, in: 1 ... 10)
            .accessibilityIdentifier("requests-service-guests")
    }

    @ViewBuilder
    private var proof: some View {
        Button {
            picks = true
        } label: {
            Label(model.proof?.name ?? copy("proof.choose"), systemImage: "paperclip")
                .frame(minHeight: CGFloat.five.minTapTarget)
        }
        .accessibilityIdentifier("requests-service-proof")
        let limit = "\(ServiceRequestModel.proofLimit / (1024 * 1024))"
        if let rejection = model.rejection {
            Text(files(rejection.copyKey).replacingOccurrences(of: "%@", with: limit))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.destructive)
        } else {
            Text(files("upload.hint").replacingOccurrences(of: "%@", with: limit))
                .font(Font.five.secondary)
                .foregroundStyle(Color.five.inkSecondary)
        }
    }

    private func date(_ key: String, _ value: Binding<Date>, identifier: String) -> some View {
        WorkDatePicker(label: copy(key), date: value, language: copy.language, identifier: identifier)
    }
}
