import CoreNetwork
import DesignSystem
import SwiftUI

struct PlaceDetailPage: View {
    @State private var model: PlaceChangeModel
    @State private var confirmsDelete = false
    @State private var showsMap = false
    private let close: () -> Void

    init(list: PlacesModel, place: PlaceSetup, close: @escaping () -> Void) {
        _model = State(initialValue: PlaceChangeModel(list: list, place: place))
        self.close = close
    }

    private var copy: AttendanceCopy {
        AttendanceCopy(language: model.list.context.language)
    }

    var body: some View {
        Form {
            PlaceChangeNotice(model: model, copy: copy)
            if let place = model.place {
                details(place)
                if model.needsReview {
                    Section {
                        Button(LiveCopy.retry(copy.language)) { Task { await model.reviewCurrent() } }
                            .frame(minHeight: CGFloat.five.minTapTarget)
                            .accessibilityIdentifier("place-review-current")
                    }
                }
                nameSection
                pinSection(place)
                deleteSection
            }
        }
        .scrollContentBackground(.hidden)
        .background(Color.five.canvas)
        .navigationTitle(model.place?.name ?? model.name)
        .onChange(of: model.deleted) { _, deleted in
            if deleted {
                close()
            }
        }
        .sheet(isPresented: $showsMap) {
            PlacePinSheet(model: model, copy: copy) { showsMap = false }
                .environment(\.layoutDirection, copy.language.layoutDirection)
        }
    }

    private func details(_ place: PlaceSetup) -> some View {
        Section(copy("places.details")) {
            if place.pins.isEmpty {
                Text(copy("places.noPin"))
                    .accessibilityIdentifier("place-no-pin")
            }
            ForEach(place.pins) { pin in
                VStack(alignment: .leading, spacing: CGFloat.five.space4) {
                    Text(pin.name)
                        .font(Font.five.headline)
                    Text(copy("places.meters").replacingOccurrences(
                        of: "%@", with: copy.number(Int(pin.radiusMeters.rounded()))
                    ))
                    Text(FiveLocalization.isolateLTR("\(pin.latitude), \(pin.longitude)"))
                        .accessibilityLabel("\(copy("places.location")): \(pin.latitude), \(pin.longitude)")
                }
                .accessibilityElement(children: .combine)
            }
            LabeledContent(copy("places.spotPhotos"), value: copy.number(place.spotPhotos))
            LabeledContent(
                copy("places.spot"),
                value: copy(place.spotReady ? "places.spotReady" : "places.spotNotReady")
            )
        }
    }

    private var nameSection: some View {
        Section(copy("places.rename")) {
            TextField(copy("places.name"), text: $model.name)
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("place-name")
            if model.showsInvalid, !(1 ... 80).contains(model.name.trimmingCharacters(in: .whitespaces).count) {
                Text(copy("places.error.shortName"))
                    .font(Font.five.secondary)
                    .foregroundStyle(Color.five.destructive)
            }
            Button(copy("places.saveName")) {
                Task { await model.rename() }
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .disabled(!model.canSend || model.name == model.place?.name)
            .accessibilityIdentifier("place-rename")
        }
    }

    private func pinSection(_ place: PlaceSetup) -> some View {
        Section {
            Button(copy(place.pins.isEmpty ? "places.setPin" : "places.movePin")) {
                showsMap = true
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .disabled(!model.canSend)
            .accessibilityIdentifier("place-pin")
        }
    }

    private var deleteSection: some View {
        let title = copy("places.deleteQuestion")
        return Section {
            Button(copy("places.delete"), role: .destructive) {
                confirmsDelete = true
            }
            .frame(minHeight: CGFloat.five.minTapTarget)
            .disabled(!model.canSend)
            .accessibilityIdentifier("place-delete")
            .confirmationDialog(title, isPresented: $confirmsDelete, titleVisibility: .visible) {
                Button(copy("places.delete"), role: .destructive) {
                    Task { await model.delete() }
                }
            }
        }
    }
}

/// What happened to the last change: saved, refused with the reason, or still to be checked.
struct PlaceChangeNotice: View {
    let model: PlaceChangeModel
    let copy: AttendanceCopy

    var body: some View {
        switch model.phase {
        case .idle:
            EmptyView()
        case .sending:
            Section {
                ProgressView(copy("request.sending"))
            }
        case .saved:
            Section {
                Label(copy("places.changeSaved"), systemImage: "checkmark.circle")
                    .accessibilityIdentifier("place-saved")
            }
        case .observed:
            Section {
                Text(copy("places.observed"))
                    .foregroundStyle(Color.five.inkSecondary)
                    .accessibilityIdentifier("place-observed")
            }
        case let .refused(problem):
            Section {
                Text(problem.message ?? copy("places.refused"))
                    .foregroundStyle(Color.five.destructive)
                    .accessibilityIdentifier("place-refused")
            }
        case .unconfirmed:
            Section {
                Text(copy("places.unconfirmed"))
                    .accessibilityIdentifier("place-unconfirmed")
                Button(copy("places.check")) {
                    Task { await model.check() }
                }
                .frame(minHeight: CGFloat.five.minTapTarget)
                .accessibilityIdentifier("place-check")
            }
        case .notSaved:
            Section {
                Text(copy("places.notSaved"))
                    .accessibilityIdentifier("place-not-saved")
            }
        }
    }
}
